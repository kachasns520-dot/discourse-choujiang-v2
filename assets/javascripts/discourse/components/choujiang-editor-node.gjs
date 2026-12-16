import Component from "@glimmer/component";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";
import { buildEditorLotteryCard } from "../lib/choujiang-renderer.js";
import ChoujiangModal from "./choujiang-modal.gjs";

function t(key, options = {}) {
  return i18n(`js.${key}`, options);
}

function splitDateTime(value) {
  const raw = String(value || "").trim();
  const match = raw.match(/^(\d{4}-\d{2}-\d{2})?[ T]?(\d{2}:\d{2})?$/);

  return {
    date: (match && match[1]) || "",
    clock: (match && match[2]) || "",
  };
}

function composeDateTime(date, clock) {
  return `${date || ""} ${clock || "00:00"}`.trim();
}

export default class ChoujiangEditorNode extends Component {
  @service modal;

  cardElement = null;

  bindCard = modifier((element) => {
    this.cardElement = element;
    this.paint();
  });

  get lottery() {
    return this.args.node.attrs;
  }

  get description() {
    if (!this.args.getPos || !this.args.view) {
      return "";
    }

    const pos = this.args.getPos();
    const node = this.args.view.state.doc.nodeAt(pos);

    if (!node) {
      return "";
    }

    return node.textBetween(0, node.content.size, "\n", "\n");
  }

  get attrs() {
    return this.args.node?.attrs || {};
  }

  get startParts() {
    return splitDateTime(this.lottery.startTime);
  }

  get drawParts() {
    return splitDateTime(this.lottery.drawTime);
  }

  @action
  stopEditor(event) {
    event.stopPropagation();
  }

  @action
  patchAttrs(patch) {
    this.updateNode({
      ...this.lottery,
      description: this.description,
      ...patch,
    });
  }

  @action
  onTextInput(field, event) {
    event.stopPropagation();
    this.patchAttrs({ [field]: event.target.value });
  }

  // events 的做法：日期/时间就在卡片里改，不走弹窗
  @action
  onTimePartInput(field, part, event) {
    event.stopPropagation();

    const value = event.target.value;
    const current = splitDateTime(this.lottery[field]);
    const next =
      part === "date"
        ? composeDateTime(value, current.clock)
        : composeDateTime(current.date, value);

    this.patchAttrs({ [field]: next });
  }

  paint() {
    if (!this.cardElement) {
      return;
    }

    this.cardElement.innerHTML = buildEditorLotteryCard(
      this.lottery,
      this.description,
    );

    this.cardElement
      .querySelectorAll(
        ".choujiang-card__settings, .composer-choujiang-preview__settings-button, [data-choujiang-preview-field]",
      )
      .forEach((target) => {
        target.addEventListener("click", (event) => {
          event.preventDefault();
          event.stopPropagation();
          this.openAdvancedSettings();
        });
      });
  }

  updateNode(data) {
    if (!this.args.getPos || !this.args.view) {
      return;
    }

    const { view } = this.args;
    const pos = this.args.getPos();
    const node = view.state.doc.nodeAt(pos);

    if (!node) {
      return;
    }

    const attrs = {
      ...node.attrs,
      name: data.name,
      prize: data.prize,
      winners: String(data.winners),
      startTime: data.startTime || "",
      drawTime: data.drawTime,
      timeZone: data.timeZone,
      minimumPoints: String(data.minimumPoints),
      participationCost: String(data.participationCost),
      imageUrl: data.imageUrl,
    };
    let tr = view.state.tr.setNodeMarkup(pos, null, attrs);
    const contentStart = pos + 1;
    const contentEnd = pos + node.nodeSize - 1;

    tr = tr.delete(contentStart, contentEnd);

    if (data.description) {
      const paragraph = view.state.schema.nodes.paragraph.create(
        null,
        view.state.schema.text(data.description),
      );
      tr = tr.insert(contentStart, paragraph);
    }

    view.dispatch(tr);
    this.paint();
  }

  @action
  deleteNode(event) {
    event?.preventDefault?.();

    if (!this.args.getPos || !this.args.view) {
      return;
    }

    const { view } = this.args;
    const pos = this.args.getPos();
    const node = view.state.doc.nodeAt(pos);

    if (!node) {
      return;
    }

    const tr = view.state.tr.delete(pos, pos + node.nodeSize);
    view.dispatch(tr);
    view.focus();
  }

  @action
  openAdvancedSettings(event) {
    event?.preventDefault?.();
    event?.stopPropagation?.();

    const data = {
      ...this.lottery,
      description: this.description,
    };

    this.modal.show(ChoujiangModal, {
      model: {
        data,
        onUpdate: (updatedData) => this.updateNode(updatedData),
        onDelete: () => this.deleteNode(),
      },
    });
  }

  <template>
    <div class="composer-choujiang-node composer-choujiang-node--card">
      <div class="composer-choujiang__card">
        <div class="composer-choujiang__card-inner" {{this.bindCard}}></div>
        <div class="composer-choujiang__actions">
          <DButton
            class="btn-flat composer-choujiang__settings-button"
            title={{t "choujiang.composer.advanced_settings_button"}}
            @action={{this.openAdvancedSettings}}
            @icon="gear"
          />
          <DButton
            class="btn-flat composer-choujiang__delete-button"
            title={{t "choujiang.composer.delete_button"}}
            @action={{this.deleteNode}}
            @icon="trash-can"
          />
        </div>

        <div class="composer-choujiang__inline-editor">
          <input
            class="composer-choujiang__inline-name"
            placeholder="活动名称"
            type="text"
            value={{this.lottery.name}}
            {{on "input" (fn this.onTextInput "name")}}
            {{on "keydown" this.stopEditor}}
            {{on "click" this.stopEditor}}
          />

          <div class="composer-choujiang__inline-row">
            <span class="composer-choujiang__inline-label">开始</span>
            <input
              type="date"
              value={{this.startParts.date}}
              {{on "change" (fn this.onTimePartInput "startTime" "date")}}
              {{on "keydown" this.stopEditor}}
              {{on "click" this.stopEditor}}
            />
            <input
              type="time"
              value={{this.startParts.clock}}
              {{on "change" (fn this.onTimePartInput "startTime" "clock")}}
              {{on "keydown" this.stopEditor}}
              {{on "click" this.stopEditor}}
            />
            <span class="composer-choujiang__inline-arrow">→</span>
            <span class="composer-choujiang__inline-label">开奖</span>
            <input
              type="date"
              value={{this.drawParts.date}}
              {{on "change" (fn this.onTimePartInput "drawTime" "date")}}
              {{on "keydown" this.stopEditor}}
              {{on "click" this.stopEditor}}
            />
            <input
              type="time"
              value={{this.drawParts.clock}}
              {{on "change" (fn this.onTimePartInput "drawTime" "clock")}}
              {{on "keydown" this.stopEditor}}
              {{on "click" this.stopEditor}}
            />
          </div>

          <div class="composer-choujiang__inline-row">
            <span class="composer-choujiang__inline-label">奖品</span>
            <input
              type="text"
              value={{this.lottery.prize}}
              {{on "input" (fn this.onTextInput "prize")}}
              {{on "keydown" this.stopEditor}}
              {{on "click" this.stopEditor}}
            />
            <span class="composer-choujiang__inline-label">名额</span>
            <input
              min="1"
              type="number"
              value={{this.lottery.winners}}
              {{on "input" (fn this.onTextInput "winners")}}
              {{on "keydown" this.stopEditor}}
              {{on "click" this.stopEditor}}
            />
          </div>
        </div>
      </div>
    </div>
  </template>
}



