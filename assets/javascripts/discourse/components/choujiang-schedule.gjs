import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { i18n } from "discourse-i18n";

const STORAGE_KEY = "choujiang-schedule-collapsed";
const MAX_ITEMS = 6;

// 抽奖日程：只读 choujiang_records，不碰 discourse-events。
// 挂在核心 outlet `before-list-area` 上（就在 #list-area 前面），
// 桌面用 float 排成右栏、把列表挤窄；手机改成列表上方的折叠条。
//
// 没有待开奖的抽奖时整块不渲染：空块会占掉侧栏一行高度，
// 也会在列表上方留一条空白（官方样式指南：容器要放在条件里，
// 内容为空时不输出容器）。
export default class ChoujiangSchedule extends Component {
  @service capabilities;
  @service currentUser;
  @service router;
  @service siteSettings;

  @tracked lotteries = [];
  @tracked loading = true;
  @tracked collapsedChoice = null;

  constructor(owner, args) {
    super(owner, args);
    // 构造时就取数据：didInsert 那一刻分类还没就绪，会拿到一次空结果且不重试
    this.load();
  }

  get enabled() {
    return this.siteSettings.choujiang_schedule_enabled !== false;
  }

  // 留空 = 所有列表页都显示；填了分类 = 只在这些分类页显示
  get categoryIds() {
    const raw = this.siteSettings.choujiang_schedule_category_ids;
    if (!raw) {
      return [];
    }

    return String(raw)
      .split(/[|,\n]/)
      .map((value) => Number.parseInt(value, 10))
      .filter((value) => Number.isFinite(value) && value > 0);
  }

  get currentCategoryId() {
    const params = this.router.currentRoute?.params ?? {};
    const fromRoute = Number.parseInt(params.category_id, 10);
    if (Number.isFinite(fromRoute) && fromRoute > 0) {
      return fromRoute;
    }

    const badge = document.querySelector(".badge-category[data-category-id]");
    return Number.parseInt(badge?.dataset?.categoryId, 10);
  }

  // 插件没关、并且确实有待开奖的抽奖，才渲染。
  // 加载中先不渲染，避免出现「先空一块再填上」的跳动。
  get shouldRender() {
    return this.enabled && !this.loading && this.lotteries.length > 0;
  }

  get mobile() {
    return !this.capabilities.viewport.sm;
  }

  get items() {
    return this.lotteries.slice(0, MAX_ITEMS).map((lottery) => ({
      ...lottery,
      monthText: this.monthLabel(lottery.draw_time),
      dayText: this.dayLabel(lottery.draw_time),
      drawText: this.formatTime(lottery.draw_time),
    }));
  }

  get isCollapsed() {
    if (this.collapsedChoice !== null) {
      return this.collapsedChoice;
    }

    // 默认展开：折叠成一行会让人以为没有这个功能（实测被当成"移动端看不到"）
    return false;
  }

  @action
  toggle() {
    this.collapsedChoice = !this.isCollapsed;
    try {
      localStorage.setItem(STORAGE_KEY, this.collapsedChoice ? "1" : "0");
    } catch {
      // 存储不可用时本次仍然生效
    }
  }

  @action
  async load() {
    if (!this.enabled) {
      this.loading = false;
      return;
    }

    this.restoreChoice();

    try {
      const data = await ajax("/choujiang/lottery/schedule.json", {
        data: { category_id: this.categoryIds.join(","), limit: MAX_ITEMS },
      });
      this.lotteries = data?.lotteries ?? [];
    } catch {
      this.lotteries = [];
    } finally {
      this.loading = false;
    }
  }

  restoreChoice() {
    try {
      const stored = localStorage.getItem(STORAGE_KEY);
      if (stored === "1" || stored === "0") {
        this.collapsedChoice = stored === "1";
      }
    } catch {
      // 忽略
    }
  }

  get timezone() {
    return this.currentUser?.user_option?.timezone;
  }

  zoneOption() {
    return this.timezone ? { timeZone: this.timezone } : {};
  }

  formatTime(value) {
    const date = new Date(value);
    if (Number.isNaN(date.getTime())) {
      return "";
    }

    return date.toLocaleString(undefined, {
      ...this.zoneOption(),
      month: "numeric",
      day: "numeric",
      hour: "2-digit",
      minute: "2-digit",
    });
  }

  monthLabel(value) {
    const date = new Date(value);
    if (Number.isNaN(date.getTime())) {
      return "";
    }

    return date.toLocaleDateString(undefined, {
      ...this.zoneOption(),
      month: "short",
    });
  }

  dayLabel(value) {
    const date = new Date(value);
    return Number.isNaN(date.getTime()) ? "" : date.getDate();
  }

  <template>
    {{#if this.shouldRender}}
      <section
        class="choujiang-schedule {{if this.isCollapsed 'is-collapsed'}}"
        data-choujiang-schedule
      >
        <header class="choujiang-schedule__header">
          <h3 class="choujiang-schedule__heading">
            {{i18n "choujiang.schedule.heading"}}
          </h3>
          <button
            type="button"
            class="btn-flat choujiang-schedule__toggle"
            aria-expanded={{if this.isCollapsed "false" "true"}}
            {{on "click" this.toggle}}
          >
            {{#if this.isCollapsed}}
              {{i18n "choujiang.schedule.show"}}
            {{else}}
              {{i18n "choujiang.schedule.hide"}}
            {{/if}}
          </button>
        </header>

        {{#unless this.isCollapsed}}
          <div class="choujiang-schedule__list">
            {{#each this.items as |lottery|}}
              <a class="choujiang-schedule__item" href={{lottery.topic_url}}>
                <span class="choujiang-schedule__date">
                  <span class="choujiang-schedule__month">{{lottery.monthText}}</span>
                  <span class="choujiang-schedule__day">{{lottery.dayText}}</span>
                </span>
                <span class="choujiang-schedule__body">
                  <span class="choujiang-schedule__title">{{lottery.title}}</span>
                  <span class="choujiang-schedule__meta">
                    {{lottery.prize}} · {{i18n "choujiang.schedule.draw_at" time=lottery.drawText}} · {{i18n "choujiang.schedule.participants" count=lottery.participants_count}}
                  </span>
                </span>
              </a>
            {{/each}}
          </div>
        {{/unless}}
      </section>
    {{/if}}
  </template>
}
