import Component from "@glimmer/component";
import { i18n } from "discourse-i18n";

const MINUTE_MS = 60 * 1000;
const HOUR_MS = 60 * MINUTE_MS;
const DAY_MS = 24 * HOUR_MS;

export default class ChoujiangCountdown extends Component {
  <template>
    {{~#if this.shouldRender~}}
      <span class="header-topic-title-suffix-outlet choujiang-topic-countdown">
        <span
          class={{this.badgeClass}}
          data-draw-time={{this.drawTime}}
          title={{this.title}}
        >
          {{this.label}}
        </span>
      </span>
    {{~/if~}}
  </template>

  get shouldRender() {
    return Boolean(this.drawTime);
  }

  get drawTime() {
    return this.args.outletArgs.topic.choujiang_draw_time;
  }

  get isDrawn() {
    return Boolean(this.args.outletArgs.topic.choujiang_drawn);
  }

  get badgeClass() {
    return `choujiang-topic-countdown__badge ${
      this.isDrawn ? "is-drawn" : "is-pending"
    }`;
  }

  get title() {
    const date = new Date(this.drawTime);
    if (Number.isNaN(date.getTime())) {
      return "";
    }

    return i18n("choujiang.topic_list.draw_time_title", {
      time: date.toLocaleString(),
    });
  }

  get label() {
    if (this.isDrawn) {
      return i18n("choujiang.topic_list.drawn");
    }

    const date = new Date(this.drawTime);
    if (Number.isNaN(date.getTime())) {
      return "";
    }

    const remainingMs = date.getTime() - Date.now();
    if (remainingMs <= 0) {
      return i18n("choujiang.topic_list.due");
    }

    return i18n("choujiang.topic_list.remaining", {
      duration: this.durationLabel(remainingMs),
    });
  }

  durationLabel(remainingMs) {
    const days = Math.floor(remainingMs / DAY_MS);
    const hours = Math.floor((remainingMs % DAY_MS) / HOUR_MS);
    const minutes = Math.max(1, Math.floor((remainingMs % HOUR_MS) / MINUTE_MS));

    if (days > 0) {
      return i18n("choujiang.topic_list.duration_days_hours", {
        days,
        hours,
      });
    }

    if (hours > 0) {
      return i18n("choujiang.topic_list.duration_hours_minutes", {
        hours,
        minutes,
      });
    }

    return i18n("choujiang.topic_list.duration_minutes", { minutes });
  }
}
