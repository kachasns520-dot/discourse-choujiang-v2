import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import getURL from "discourse/lib/get-url";
import DModal from "discourse/ui-kit/d-modal";
import { i18n } from "discourse-i18n";

function t(key, fallback, options = {}) {
  const translated = i18n(key, options);
  return translated && translated !== key ? translated : fallback;
}

function avatarUrl(template, size = 45) {
  const value = String(template || "");
  return value ? getURL(value.replace("{size}", String(size))) : "";
}

export default class ChoujiangParticipantsModal extends Component {
  @tracked isLoading = true;
  @tracked error = false;
  @tracked participants = [];
  @tracked participantsCount = Number(this.args.model?.count || 0);

  constructor() {
    super(...arguments);
    this.fetchParticipants();
  }

  get title() {
    return t("js.choujiang.cards.participant_modal_title", "Participants");
  }

  get countLabel() {
    return `${this.participantsCount} ${t(
      "js.choujiang.cards.participants_label",
      "participants"
    )}`;
  }

  get hasParticipants() {
    return this.participants.length > 0;
  }

  get cappedLabel() {
    if (this.participantsCount <= this.participants.length) {
      return null;
    }

    return t(
      "js.choujiang.cards.participant_modal_capped",
      "Showing first %{count} participants.",
      { count: this.participants.length }
    );
  }

  nameFor(participant) {
    return participant.name || participant.username;
  }

  avatarFor(participant) {
    return avatarUrl(participant.avatar_template, 45);
  }

  titleFor(participant) {
    const rank = participant.winner_rank ? ` #${participant.winner_rank}` : "";
    return `${participant.username}${rank}`;
  }

  async fetchParticipants() {
    const topicId = this.args.model?.topicId;
    if (!topicId) {
      this.error = true;
      this.isLoading = false;
      return;
    }

    try {
      const response = await fetch(
        getURL(`/choujiang/participants.json?topic_id=${topicId}&all=true`),
        {
          credentials: "same-origin",
          headers: { Accept: "application/json" },
        }
      );

      if (!response.ok) {
        this.error = true;
        return;
      }

      const payload = await response.json();
      this.participants = payload?.participants || [];
      this.participantsCount = Number(payload?.participants_count || 0);
      this.args.model?.onRefresh?.(payload);
    } catch {
      this.error = true;
    } finally {
      this.isLoading = false;
    }
  }

  <template>
    <DModal
      class="choujiang-participants-modal"
      @closeModal={{@closeModal}}
      @title={{this.title}}
    >
      <:body>
        <div class="choujiang-participants-modal__meta">
          {{this.countLabel}}
        </div>

        {{#if this.isLoading}}
          <p class="choujiang-participants-modal__state">
            {{t
              "js.choujiang.cards.participant_modal_loading"
              "Loading participants..."
            }}
          </p>
        {{else if this.error}}
          <p class="choujiang-participants-modal__state">
            {{t
              "js.choujiang.cards.participant_modal_error"
              "Could not load participants."
            }}
          </p>
        {{else if this.hasParticipants}}
          <ul class="choujiang-participants-modal__list">
            {{#each this.participants as |participant|}}
              <li class="choujiang-participants-modal__item">
                <a
                  class="choujiang-participants-modal__user"
                  data-user-card={{participant.username}}
                  title={{this.titleFor participant}}
                >
                  <img
                    alt={{participant.username}}
                    class="avatar"
                    height="24"
                    src={{this.avatarFor participant}}
                    width="24"
                  />
                  <span class="username">
                    {{this.nameFor participant}}
                  </span>
                </a>
              </li>
            {{/each}}
          </ul>

          {{#if this.cappedLabel}}
            <p class="choujiang-participants-modal__capped">
              {{this.cappedLabel}}
            </p>
          {{/if}}
        {{else}}
          <p class="choujiang-participants-modal__state">
            {{t
              "js.choujiang.cards.participant_modal_empty"
              "No participants yet."
            }}
          </p>
        {{/if}}
      </:body>
    </DModal>
  </template>
}
