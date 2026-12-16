# discourse-抽奖插件

## 功能简介
- 发起人可在指定板块/标签下按固定格式发帖发起抽奖
- 抽奖帖需写明：抽奖名称、活动奖品、获奖人数、开奖时间、简单说明
- 用户按要求回复即参与，无需点击按钮
- 到开奖时间自动抽奖，剔除发起人和重复用户
- 自动在主题内公布中奖名单
- 自动将抽奖主题添加【已开奖】
- 自动添加标签“抽奖结束”
- 中奖者会在中奖帖子中显示中奖
- 会自动发送系统信息给中奖者通知
- 自动开奖后自动锁定主贴，不可编辑及回帖(0710)
- **新增：模态框创建工具**。点击编辑器工具栏的 🎁 按钮即可通过可视化表单创建抽奖，支持实时校验（格式、人数等）。
- 发帖增加[抽奖]...[/抽奖]标签；建议一帖只放一个抽奖活动，并以插件内置卡片展示。
- 新增：支持为单次抽奖设定“最低积分”门槛（积分来自 discourse-gamification 插件）。若未设置或为 0，表示不限制；低于门槛的用户会被自动忽略，并在话题页提示。

## 当前实现说明
- 前端界面已内置在插件中，不需要再额外复制 CSS / JS 到主题组件
- 创建入口位于编辑器工具栏的 🎁 按钮，使用 Discourse `DModal` 组件弹出表单
- 抽奖卡片仍然基于 `[抽奖]...[/抽奖]` 和 `[抽奖结果]...[/抽奖结果]` 块渲染，方便与现有帖子内容兼容
- 插件代码已按较新的 Discourse 插件结构整理，`plugin.rb` 保留入口和 hook，模型与核心代码在插件初始化中加载

## 使用方法
1. 管理员设置允许抽奖的标签（如 抽奖活动）
2. 发帖格式示例：
   ```
   [抽奖]
   抽奖名称：2025年夏季抽奖
   活动奖品：蓝牙耳机一副
   获奖人数：2
   开奖时间：2025-07-10 20:00
   最低积分：10
   简单说明：每人仅限一次，仅限回复参与（一句话）
   [/抽奖]

   其他活动说明、介绍

   ```
3. 用户只需回复参与
4. 插件自动开奖并公布结果

## 安装方法
参考 Discourse 插件安装说明，将本插件仓库添加到 app.yml
```
- git clone https://github.com/maiizii/discourse-choujiang.git
```

## 前端显示
- 本插件已经注册并加载自己的前端资源：
  - `assets/javascripts/discourse/initializers/choujiang.js`
  - `assets/stylesheets/choujiang.css`
- 如果需要继续自定义外观，建议直接修改插件中的上述文件，而不是再复制到主题组件里

## 2026-10-23 改版记录（Aside）

**外观：沿用 discourse-events 的事件卡片结构，不另起一套样式。**
卡片 = `.discourse-post-event > .discourse-post-event-widget`，里面依次是：

1. `section.event__section.event-image`（活动图片，16:9 裁切、圆角，和事件图一致；图片置顶）
2. `header.event-header`：`.event-date`（月份/日期两块）+ `.event-info`（名称 + 状态·创建者）
3. 若干 `section.event__section`：开奖时间（clock）、奖品（award）、名额（trophy）、门槛与成本、参与人头像（event-invitees）、说明
4. `section.event-actions.event-status`：回复参与的行动条

配色、圆角、间距全部由 events 插件的 SCSS 提供，跟着论坛主题走。

**编辑器里也是同一张卡**
富文本编辑器插入抽奖后不再显示表单，而是直接显示这张卡片：点卡片上任意字段或右上角齿轮都会打开同一个设置弹窗，右上角垃圾桶删除。markdown 编辑器的右侧预览里，字段是就地编辑（内联小表单），齿轮进完整设置。

**行为修复**
- 已开奖帖同时含抽奖块和结果块时，只渲染结果卡（原来会出现「进行中 + 已开奖」两张卡）。
- 回帖解禁：发起人、管理团队、已参与的用户都能继续回帖讨论；只有第一次回复计入参与，重复回复不重复扣分。管理团队回复不计入参与。
- 招新任务 `jobs/choujiang_orphan_cleanup.rb`（每 6 小时）：清理主题已删除的抽奖记录，未开奖的先退款。首次运行清理 381 条残留。
- `jobs/regular/choujiang_draw_failed.rb`：开奖连续失败 3 次给管理员发站内信。

**回滚**：`/tmp/choujiang-rollback-20261023.tgz`（改版前完整插件）。


## 后台管理页（2026-10-24 新增）

地址：`/admin/plugins/discourse-choujiang/lotteries`（管理员，插件页左侧「抽奖管理」页签也能进）

- 列表：标题（可点）/ 开奖时间（浏览器本地时间）/ 状态色块（未开奖橙·已开奖绿·失败红）/ 参与人数 / 中奖人数 / 失败原因 / 操作
- 顶部：状态筛选（全部·未开奖·失败·已开奖，带计数）+ 刷新 + 汇总
- 操作：未开奖和失败的行有「立即开奖」（二次确认），已开奖的行是「查看中奖」链接
- 数据：`GET /choujiang/admin/list.json`、`POST /choujiang/admin/draw.json`（都是 `ensure_staff`）

文件：

- `assets/javascripts/discourse/choujiang-admin-route-map.js`（路由 `adminPlugins.show.choujiang-lotteries`）
- `assets/javascripts/discourse/initializers/choujiang-admin-plugin-configuration-nav.js`（插件页页签）
- `assets/javascripts/discourse/routes/admin-plugins/show/choujiang-lotteries.js`
- `assets/javascripts/discourse/templates/admin-plugins/show/choujiang-lotteries.gjs`
- `assets/javascripts/discourse/components/choujiang-admin-lotteries.gjs`
- `assets/stylesheets/choujiang-admin.css`（plugin.rb 里 `register_asset`）
- `app/controllers/discourse_choujiang/admin_page_controller.rb`（HTML 外壳，`render body: nil`）

**关键坑**：只加 Ember 路由不够。Rails 侧必须有一条真实路由接住这个 HTML 地址，否则插件 engine 挂在 `/choujiang` 上、命中不到，直接 404（只有 `.json` 能进 engine）。做法照官方插件：`plugin.rb` 里

```ruby
Discourse::Application.routes.append do
  scope "/admin/plugins/discourse-choujiang", constraints: AdminConstraint.new do
    get "/lotteries" => "discourse_choujiang/admin_page#show"
  end
end
```

部署（改前端必带 precompile；改 CSS 必清缓存）：

```bash
docker exec app bash -lc "cd /var/www/discourse && su discourse -c 'cd /var/www/discourse && RAILS_ENV=production LOAD_PLUGINS=1 bundle exec rake assets:precompile'"
su postgres -c "psql -d discourse -c 'truncate stylesheet_cache;'"
sv restart unicorn
```

实测：139 条记录正常列出；对未开奖场次点「立即开奖」→ 二次确认 → 变成已开奖（绿）+ 顶部提示中奖名单；非管理团队账号调这两个接口都是 403。
