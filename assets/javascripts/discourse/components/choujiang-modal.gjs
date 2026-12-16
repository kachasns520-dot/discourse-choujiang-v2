import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { Input, Textarea } from "@ember/component";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import moment from "moment";
import Form from "discourse/components/form";
import UppyImageUploader from "discourse/components/uppy-image-uploader";
import TimezoneInput from "discourse/select-kit/components/timezone-input";
import DButton from "discourse/ui-kit/d-button";
import DDateTimeInput from "discourse/ui-kit/d-date-time-input";
import DModal from "discourse/ui-kit/d-modal";
import { i18n } from "discourse-i18n";
import {
  normalizeLotteryData,
  serializeChoujiangBlock,
} from "../lib/choujiang-block.js";
import { siteSettingNumber, siteSettingsObject } from "../lib/choujiang-settings.js";
import {
  normalizeSiteTimeInput,
  parseSiteTimeToMs,
} from "../lib/choujiang-time.js";

function t(key, options = {}) {
  return i18n(`js.${key}`, options);
}

function normalizeInput(value) {
  return String(value ?? "")
    .replace(/[\r\n]+/g, " ")
    .replace(/\[\/?抽奖\]/g, "")
    .trim();
}

function timeInZone(value, timeZone) {
  const raw = String(value || "").trim();
  if (!raw) {
    return null;
  }

  const ms = parseSiteTimeToMs(raw, timeZone);
  return Number.isFinite(ms) ? moment(ms).tz(timeZone) : null;
}

function timeToString(value) {
  return value ? value.format("YYYY-MM-DD HH:mm") : "";
}

export default class ChoujiangModal extends Component {
  @tracked name = "";
  @tracked prize = "";
  @tracked winners = 1;
  @tracked startTime = null;
  @tracked drawTime = null;
  @tracked timeZone = "Asia/Shanghai";
  @tracked points = 0;
  @tracked cost = 0;
  @tracked description = "";
  @tracked imageUrl = null;
  @tracked touched = {};
  @tracked confirmingDelete = false;

  // FormKit 需要一个 data 对象，字段值仍以组件内的 tracked 属性为准
  formData = {};

  constructor(owner, args) {
    super(owner, args);
    const data = args.model?.data || args.model || {};
    const normalized = normalizeLotteryData(
      {
        ...data,
        drawTime: normalizeSiteTimeInput(data.drawTime || data.time || ""),
        minimumPoints: data.minimumPoints ?? data.points,
        participationCost: data.participationCost ?? data.cost,
      },
      siteSettingsObject()
    );

    this.name = normalized.name;
    this.prize = normalized.prize;
    this.winners = normalized.winners;
    this.startTime = timeInZone(normalized.startTime, normalized.timeZone);
    this.drawTime = timeInZone(normalized.drawTime, normalized.timeZone);

    // 新建时给个默认区间：开奖=明天同一时刻；缺开始时间时补“现在”，避免空着
    if (!this.drawTime) {
      this.drawTime = moment.tz(normalized.timeZone || "Asia/Shanghai").add(1, "day");
    }
    this.startTime = this.startTime || moment.tz(normalized.timeZone || "Asia/Shanghai");
    this.timeZone = String(normalized.timeZone || "Asia/Shanghai");
    this.points = normalized.minimumPoints;
    this.cost = normalized.participationCost;
    this.description = normalized.description;
    this.imageUrl = normalized.imageUrl;
  }

  get isEditMode() {
    return Boolean(this.args.model?.onUpdate);
  }

  get saveLabel() {
    return this.isEditMode
      ? "choujiang.save_settings_button"
      : "choujiang.insert_button";
  }

  get timeZoneLabel() {
    return String(this.timeZone || "Asia/Shanghai");
  }

  get maxWinners() {
    return siteSettingNumber("choujiang_max_winners");
  }

  get maxParticipationCost() {
    return siteSettingNumber("choujiang_max_participation_cost");
  }

  get maxMinimumPoints() {
    return siteSettingNumber("choujiang_max_minimum_points");
  }

  get drawTimeError() {
    if (!this.drawTime) {
      return "请选择开奖时间";
    }

    if (this.drawTime.valueOf() <= Date.now()) {
      return "开奖时间已过，请选一个将来的时间";
    }

    if (this.startTime && this.startTime.valueOf() >= this.drawTime.valueOf()) {
      return "开始时间必须早于开奖时间";
    }

    return null;
  }

  get startTimeError() {
    if (!this.startTime) {
      return "请选择开始时间";
    }

    // 新建时不允许挑过去的时间；编辑旧帖时它的开始时间本来已过，放行
    if (!this.isEditMode && this.startTime.valueOf() < Date.now() - 5 * 60 * 1000) {
      return "开始时间不能早于现在";
    }

    if (
      this.startTime &&
      this.drawTime &&
      this.startTime.valueOf() >= this.drawTime.valueOf()
    ) {
      return "开始时间必须早于开奖时间";
    }

    return null;
  }

  get isInvalid() {
    return (
      !normalizeInput(this.name) ||
      !normalizeInput(this.prize) ||
      Boolean(this.startTimeError) ||
      Boolean(this.drawTimeError) ||
      Number(this.winners) < 1 ||
      (this.maxWinners > 0 && Number(this.winners) > this.maxWinners) ||
      (this.maxParticipationCost >= 0 && Number(this.cost) > this.maxParticipationCost) ||
      (this.maxMinimumPoints >= 0 && Number(this.points) > this.maxMinimumPoints)
    );
  }

  get normalizedData() {
    return normalizeLotteryData(
      {
        name: normalizeInput(this.name),
        prize: normalizeInput(this.prize),
        winners: this.winners,
        drawTime: timeToString(this.drawTime),
        startTime: timeToString(this.startTime),
        timeZone: this.timeZoneLabel,
        minimumPoints: this.points,
        participationCost: this.cost,
        description: this.description,
        imageUrl: this.imageUrl,
      },
      siteSettingsObject()
    );
  }

  get nameError() {
    if (this.touched.name && !normalizeInput(this.name)) {
      return t("choujiang.errors.required");
    }
    return null;
  }

  get prizeError() {
    if (this.touched.prize && !normalizeInput(this.prize)) {
      return t("choujiang.errors.required");
    }
    return null;
  }

  get winnersError() {
    if (this.touched.winners && Number(this.winners) < 1) {
      return t("choujiang.errors.invalid_winners");
    }
    if (this.maxWinners > 0 && Number(this.winners) > this.maxWinners) {
      return t("choujiang.errors.winner_count_too_high", {
        max: this.maxWinners,
      });
    }
    return null;
  }

  get pointsError() {
    if (this.maxMinimumPoints >= 0 && Number(this.points) > this.maxMinimumPoints) {
      return t("choujiang.errors.minimum_points_too_high", {
        max: this.maxMinimumPoints,
      });
    }
    return null;
  }

  get costError() {
    if (this.maxParticipationCost >= 0 && Number(this.cost) > this.maxParticipationCost) {
      return t("choujiang.errors.participation_cost_too_high", {
        max: this.maxParticipationCost,
      });
    }
    return null;
  }

  get timeError() {
    return this.drawTimeError;
  }

  @action
  submit() {
    this.touched = {
      ...this.touched,
      name: true,
      prize: true,
      time: true,
      winners: true,
      points: true,
      cost: true,
    };
    if (this.isInvalid) {return;}

    const data = this.normalizedData;

    if (this.args.model?.onUpdate) {
      this.args.model.onUpdate(data);
    } else if (this.args.model?.insertText) {
      this.args.model.insertText(serializeChoujiangBlock(data));
    }

    this.args.closeModal?.();
  }

  @action
  markTouched(fieldName) {
    if (!fieldName || this.touched[fieldName]) {
      return;
    }

    this.touched = {
      ...this.touched,
      [fieldName]: true,
    };
  }

  @action
  updateTimeZone(timeZone) {
    const next = timeZone || "Asia/Shanghai";
    const reanchor = (value) =>
      value ? moment.tz(value.format("YYYY-MM-DD HH:mm"), next) : null;

    this.startTime = reanchor(this.startTime);
    this.drawTime = reanchor(this.drawTime);
    this.timeZone = next;
  }

  // 只改日期时，DDateTimeInput 会把时分重置为“现在”；这里保留原来的时分
  mergeTimeOfDay(previous, value) {
    if (!value) {
      return null;
    }

    const next = moment(value).tz(this.timeZoneLabel);

    if (previous && previous.format("YYYY-MM-DD") !== next.format("YYYY-MM-DD")) {
      next.hour(previous.hour()).minute(previous.minute());
    }

    return next;
  }

  @action
  openDatePicker(event) {
    const input =
      event.target?.closest?.(".d-date-input")?.querySelector("input") ||
      event.currentTarget?.querySelector?.("input");

    if (!input || typeof input.showPicker !== "function") {
      return;
    }

    if (document.activeElement === input) {
      return;
    }

    try {
      input.showPicker();
    } catch {
      // 老浏览器不支持 showPicker，忽略就好
    }
  }

  @action
  updateStartTime(value) {
    this.markTouched("time");
    this.startTime = this.mergeTimeOfDay(this.startTime, value);
  }

  @action
  updateDrawTime(value) {
    this.markTouched("time");
    this.drawTime = this.mergeTimeOfDay(this.drawTime, value);
  }

  @action
  setImage(upload) {
    this.imageUrl = upload?.url || null;
  }

  @action
  removeImage() {
    this.imageUrl = null;
  }

  @action
  requestDelete() {
    if (!this.args.model?.onDelete) {
      return;
    }

    if (this.confirmingDelete) {
      this.confirmDelete();
      return;
    }

    this.confirmingDelete = true;
  }

  @action
  cancelDelete() {
    this.confirmingDelete = false;
  }

  @action
  confirmDelete() {
    if (!this.args.model?.onDelete) {
      return;
    }

    this.args.model.onDelete();
    this.args.closeModal?.();
  }

  <template>
    <DModal
      class="choujiang-creation-modal"
      @closeModal={{@closeModal}}
      @inline={{@inline}}
      @title={{t "choujiang.modal_title"}}
    >
      <:body>
        <Form @data={{this.formData}} @onSubmit={{this.submit}} as |form|>
          <form.Field
            @format="full"
            @name="name"
            @title={{t "choujiang.fields.name"}}
            @type="custom"
            @validation="required"
            as |field|
          >
            <field.Control>
              <Input
                class="choujiang-modal__input choujiang-modal__name-input"
                placeholder={{t "choujiang.placeholders.name"}}
                @type="text"
                @value={{this.name}}
                {{on "input" (fn this.markTouched "name")}}
              />
              {{#if this.nameError}}
                <div class="choujiang-modal__error">{{this.nameError}}</div>
              {{/if}}
            </field.Control>
          </form.Field>

          <form.Field
            @format="full"
            @name="prize"
            @title={{t "choujiang.fields.prize"}}
            @type="custom"
            @validation="required"
            as |field|
          >
            <field.Control>
              <Input
                class="choujiang-modal__input choujiang-modal__prize-input"
                placeholder={{t "choujiang.placeholders.prize"}}
                @type="text"
                @value={{this.prize}}
                {{on "input" (fn this.markTouched "prize")}}
              />
              {{#if this.prizeError}}
                <div class="choujiang-modal__error">{{this.prizeError}}</div>
              {{/if}}
            </field.Control>
          </form.Field>

          <form.Field
            @format="full"
            @name="winners"
            @title={{t "choujiang.fields.winners"}}
            @type="custom"
            @validation="required"
            as |field|
          >
            <field.Control>
              <Input
                class="choujiang-modal__input choujiang-modal__winners-input"
                min="1"
                @type="number"
                @value={{this.winners}}
                {{on "input" (fn this.markTouched "winners")}}
              />
              {{#if this.winnersError}}
                <div class="choujiang-modal__error">{{this.winnersError}}</div>
              {{/if}}
            </field.Control>
          </form.Field>

          <form.Field @format="full" @name="startTime" @title="开始时间" @type="custom" @validation="required" as |field|>
            <field.Control>
              <div class="choujiang-modal__datetime">
                <DDateTimeInput
                  class="choujiang-modal__date-input from"
                  @date={{this.startTime}}
                  @onChange={{this.updateStartTime}}
                  @placeholder="选择开始时间"
                  @showTime={{true}}
                  @timezone={{this.timeZoneLabel}}
                  {{on "click" this.openDatePicker}}
                />
              </div>
              {{#if this.startTimeError}}
                <div class="choujiang-modal__error">{{this.startTimeError}}</div>
              {{/if}}
            </field.Control>
          </form.Field>

          <form.Field @format="full" @name="drawTime" @title="开奖时间" @type="custom" @validation="required" as |field|>
            <field.Control>
              <div class="choujiang-modal__datetime">
                <DDateTimeInput
                  class="choujiang-modal__date-input to"
                  @date={{this.drawTime}}
                  @onChange={{this.updateDrawTime}}
                  @placeholder="选择开奖时间"
                  @relativeDate={{this.startTime}}
                  @showTime={{true}}
                  @timezone={{this.timeZoneLabel}}
                  {{on "click" this.openDatePicker}}
                />
              </div>
              {{#if this.drawTimeError}}
                <div class="choujiang-modal__error">{{this.drawTimeError}}</div>
              {{/if}}
            </field.Control>
          </form.Field>

          <form.Field
            @format="full"
            @name="timeZone"
            @title={{t "choujiang.fields.timezone"}}
            @type="custom"
            @validation="required"
            as |field|
          >
            <field.Control>
              <TimezoneInput
                class="choujiang-modal__timezone"
                @onChange={{this.updateTimeZone}}
                @value={{this.timeZoneLabel}}
              />
            </field.Control>
          </form.Field>

          <form.Field
            @format="full"
            @name="minimumPoints"
            @title={{t "choujiang.fields.points"}}
            @type="custom"
            @validation="required"
            as |field|
          >
            <field.Control>
              <Input
                class="choujiang-modal__input choujiang-modal__points-input"
                min="0"
                placeholder={{t "choujiang.placeholders.points"}}
                @type="number"
                @value={{this.points}}
                {{on "input" (fn this.markTouched "points")}}
              />
              {{#if this.pointsError}}
                <div class="choujiang-modal__error">{{this.pointsError}}</div>
              {{/if}}
            </field.Control>
          </form.Field>

          <form.Field
            @format="full"
            @name="participationCost"
            @title={{t "choujiang.fields.cost"}}
            @type="custom"
            @validation="required"
            as |field|
          >
            <field.Control>
              <Input
                class="choujiang-modal__input choujiang-modal__cost-input"
                min="0"
                placeholder={{t "choujiang.placeholders.cost"}}
                @type="number"
                @value={{this.cost}}
                {{on "input" (fn this.markTouched "cost")}}
              />
              {{#if this.costError}}
                <div class="choujiang-modal__error">{{this.costError}}</div>
              {{/if}}
            </field.Control>
          </form.Field>

          <form.Field
            @format="full"
            @name="description"
            @title={{t "choujiang.fields.description"}}
            @type="custom"
            as |field|
          >
            <field.Control>
              <Textarea
                class="choujiang-modal__textarea"
                placeholder={{t "choujiang.placeholders.description"}}
                rows="3"
                @value={{this.description}}
              />
            </field.Control>
          </form.Field>

          <form.Field
            @format="full"
            @name="imageUrl"
            @title={{t "choujiang.fields.image"}}
            @type="custom"
            as |field|
          >
            <field.Control>
              <UppyImageUploader
                class="choujiang-modal__image-uploader"
                @id="choujiang-product-image-uploader"
                @imageUrl={{this.imageUrl}}
                @onUploadDeleted={{this.removeImage}}
                @onUploadDone={{this.setImage}}
                @type="event_image"
              />
            </field.Control>
          </form.Field>
        </Form>
      </:body>


      <:footer>
        {{#if @model.onDelete}}
          <DButton
            class="btn-danger choujiang-modal__delete-button"
            @action={{this.requestDelete}}
            @label="choujiang.delete_button"
          />
          {{#if this.confirmingDelete}}
            <DButton
              class="btn-danger choujiang-modal__delete-confirm"
              @action={{this.confirmDelete}}
              @label="choujiang.delete_confirm_button"
            />
            <DButton
              class="choujiang-modal__delete-cancel"
              @action={{this.cancelDelete}}
              @label="choujiang.cancel_button"
            />
          {{/if}}
        {{/if}}
        <DButton
          class="btn-primary choujiang-modal__save-button"
          @action={{this.submit}}
          @disabled={{this.isInvalid}}
          @label={{this.saveLabel}}
        />
        <DButton @action={{@closeModal}} @label="choujiang.cancel_button" />
      </:footer>
    </DModal>
  </template>
}
