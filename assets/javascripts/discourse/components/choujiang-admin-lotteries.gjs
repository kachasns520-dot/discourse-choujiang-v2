import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { extractError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";

const PENDING = "pending";
const DRAWN = "drawn";
const FAILED = "failed";

function pad(value) {
  return String(value).padStart(2, "0");
}

function formatTime(iso) {
  if (!iso) {
    return "—";
  }
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) {
    return "—";
  }
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(
    date.getDate()
  )} ${pad(date.getHours())}:${pad(date.getMinutes())}`;
}

function statusOf(row) {
  if (row.drawn) {
    return DRAWN;
  }
  if ((row.failure_count || 0) > 0) {
    return FAILED;
  }
  return PENDING;
}

const STATUS_LABELS = {
  [PENDING]: "未开奖",
  [DRAWN]: "已开奖",
  [FAILED]: "失败",
};

export default class ChoujiangAdminLotteries extends Component {
  @service dialog;

  @tracked rows = this.args.lotteries ?? [];
  @tracked filter = "all";
  @tracked loading = false;
  @tracked drawingTopicId = null;
  @tracked flash = null;

  get counts() {
    let pending = 0;
    let drawn = 0;
    let failed = 0;

    this.rows.forEach((row) => {
      const status = statusOf(row);
      if (status === DRAWN) {
        drawn++;
      } else if (status === FAILED) {
        failed++;
      } else {
        pending++;
      }
    });

    return { total: this.rows.length, pending, drawn, failed };
  }

  get filters() {
    const counts = this.counts;
    return [
      { key: "all", label: "全部", count: counts.total },
      { key: PENDING, label: "未开奖", count: counts.pending },
      { key: FAILED, label: "失败", count: counts.failed },
      { key: DRAWN, label: "已开奖", count: counts.drawn },
    ];
  }

  get filteredRows() {
    if (this.filter === "all") {
      return this.rows;
    }
    return this.rows.filter((row) => statusOf(row) === this.filter);
  }

  @action
  setFilter(key) {
    this.filter = key;
  }

  @action
  setFlashClosed() {
    this.flash = null;
  }

  @action
  formatTime(iso) {
    return formatTime(iso);
  }

  @action
  statusOf(row) {
    return statusOf(row);
  }

  @action
  statusLabel(row) {
    return STATUS_LABELS[statusOf(row)];
  }

  @action
  async refresh() {
    this.loading = true;
    try {
      const data = await ajax("/choujiang/admin/list.json");
      this.rows = data?.lotteries ?? [];
    } catch (error) {
      this.flash = {
        type: "error",
        text: `刷新失败：${extractError(error)}`,
      };
    } finally {
      this.loading = false;
    }
  }

  @action
  async draw(row) {
    const confirmed = await this.dialog.yesNoConfirm({
      message: `确定立即开奖「${row.title || `#${row.topic_id}`}」吗？开奖后不可撤销。`,
    });

    if (!confirmed) {
      return;
    }

    this.drawingTopicId = row.topic_id;
    this.flash = null;

    try {
      const result = await ajax("/choujiang/admin/draw.json", {
        type: "POST",
        data: { topic_id: row.topic_id },
      });

      if (result?.drawn) {
        const winners = (result.winners || []).join("、");
        this.flash = {
          type: "success",
          text: `已开奖：${row.title || `#${row.topic_id}`} · 中奖 ${
            (result.winners || []).length
          } 人${winners ? `（${winners}）` : ""}`,
        };
      } else {
        this.flash = {
          type: "error",
          text: `开奖未完成：${row.title || `#${row.topic_id}`} · ${
            result?.failure_reason || "未知原因"
          }`,
        };
      }
    } catch (error) {
      this.flash = {
        type: "error",
        text: `开奖失败：${row.title || `#${row.topic_id}`} · ${extractError(
          error
        )}`,
      };
    } finally {
      this.drawingTopicId = null;
      await this.refresh();
    }
  }

  <template>
    <div class="cj-admin">
      {{#if this.flash}}
        <div class="cj-admin__flash cj-admin__flash--{{this.flash.type}}">
          <span>{{this.flash.text}}</span>
          <button
            aria-label="关闭"
            class="cj-admin__flash-close"
            type="button"
            {{on "click" (fn this.setFlashClosed)}}
          >
            ×
          </button>
        </div>
      {{/if}}

      <div class="cj-admin__toolbar">
        <div class="cj-admin__filters">
          {{#each this.filters as |item|}}
            <button
              class="cj-admin__filter
                {{if (eq this.filter item.key) "is-active"}}"
              type="button"
              {{on "click" (fn this.setFilter item.key)}}
            >
              {{item.label}}
              <span class="cj-admin__filter-count">{{item.count}}</span>
            </button>
          {{/each}}
        </div>

        <div class="cj-admin__actions">
          <span class="cj-admin__stat">
            共 {{this.counts.total}} 场 · 待开奖
            {{this.counts.pending}} · 失败
            {{this.counts.failed}}
          </span>
          <DButton
            class="btn-default cj-admin__refresh"
            @action={{this.refresh}}
            @icon="rotate"
            @isLoading={{this.loading}}
            @translatedLabel="刷新"
          />
        </div>
      </div>

      <div class="cj-admin__table-wrap {{if this.loading "is-loading"}}">
        <table class="cj-admin__table">
          <thead>
            <tr>
              <th class="cj-col-title">抽奖帖子</th>
              <th class="cj-col-time">开奖时间</th>
              <th class="cj-col-status">状态</th>
              <th class="cj-col-num">参与</th>
              <th class="cj-col-num">中奖</th>
              <th class="cj-col-reason">失败原因</th>
              <th class="cj-col-actions">操作</th>
            </tr>
          </thead>
          <tbody>
            {{#each this.filteredRows as |row|}}
              <tr class="cj-row cj-row--{{this.statusOf row}}">
                <td class="cj-col-title">
                  {{#if row.topic_url}}
                    <a
                      class="cj-row__title"
                      href={{row.topic_url}}
                      rel="noopener noreferrer"
                      target="_blank"
                    >{{row.title}}</a>
                  {{else}}
                    <span class="cj-row__title cj-row__title--gone">
                      {{row.title}}
                      已被删除
                    </span>
                  {{/if}}
                  <span class="cj-row__id">#{{row.topic_id}}</span>
                </td>
                <td class="cj-col-time">{{this.formatTime row.draw_time}}</td>
                <td class="cj-col-status">
                  <span class="cj-badge cj-badge--{{this.statusOf row}}">
                    {{this.statusLabel row}}
                  </span>
                </td>
                <td class="cj-col-num">{{row.participants}}</td>
                <td class="cj-col-num">
                  {{#if row.drawn}}
                    {{row.winners}}
                  {{else}}
                    <span class="cj-muted">—</span>
                  {{/if}}
                </td>
                <td class="cj-col-reason">
                  {{#if row.failure_reason}}
                    <span
                      class="cj-reason"
                      title={{row.failure_reason}}
                    >{{row.failure_reason}}</span>
                  {{else}}
                    <span class="cj-muted">—</span>
                  {{/if}}
                </td>
                <td class="cj-col-actions">
                  {{#if (eq (this.statusOf row) "drawn")}}
                    {{#if row.topic_url}}
                      <a
                        class="cj-row__link"
                        href={{row.topic_url}}
                        rel="noopener noreferrer"
                        target="_blank"
                      >{{if row.winners "查看中奖" "查看帖子"}}</a>
                    {{/if}}
                  {{else}}
                    <DButton
                      class="btn-primary cj-draw-btn"
                      @action={{fn this.draw row}}
                      @disabled={{eq this.drawingTopicId row.topic_id}}
                      @isLoading={{eq this.drawingTopicId row.topic_id}}
                      @translatedLabel="立即开奖"
                    />
                  {{/if}}
                </td>
              </tr>
            {{else}}
              <tr>
                <td class="cj-empty" colspan="7">
                  {{#if this.loading}}
                    加载中…
                  {{else}}
                    没有符合条件的抽奖
                  {{/if}}
                </td>
              </tr>
            {{/each}}
          </tbody>
        </table>
      </div>

      <p class="cj-admin__hint">
        列表按开奖时间倒序，最多显示最近 200 场；时间显示为浏览器本地时间。
      </p>
    </div>
  </template>
}
