# frozen_string_literal: true

# name: discourse-choujiang
# about: 定时自动开奖的抽奖插件
# version: 0.8
# authors: maiizii
# url: https://github.com/slo0709-byte/discourse-choujiang
# required_version: 3.2.0

enabled_site_setting :choujiang_enabled
register_asset "stylesheets/choujiang.css"
register_asset "stylesheets/choujiang-admin.css", :admin

module ::DiscourseChoujiang
  PLUGIN_NAME = "discourse-choujiang" unless const_defined?(:PLUGIN_NAME)
end

require_relative "lib/discourse_choujiang/engine"
require_relative "lib/choujiang"

after_initialize do
  Discourse::Application.routes.prepend { mount ::DiscourseChoujiang::Engine, at: "/choujiang" }

  # 后台管理页的 HTML 必须由 Rails 路由接住，否则命中不到插件 engine，只会返回 404
  Discourse::Application.routes.append do
    scope "/admin/plugins/discourse-choujiang", constraints: AdminConstraint.new do
      get "/lotteries" => "discourse_choujiang/admin_page#show"
    end
  end

  register_topic_custom_field_type(::Choujiang::TOPIC_DRAW_TIME_FIELD, :string)
  register_topic_custom_field_type(::Choujiang::TOPIC_DRAWN_FIELD, :boolean)
  add_preloaded_topic_list_custom_field(::Choujiang::TOPIC_DRAW_TIME_FIELD)
  add_preloaded_topic_list_custom_field(::Choujiang::TOPIC_DRAWN_FIELD)

  # 模型在 app/models/choujiang_record.rb 与 app/models/choujiang_participant.rb，
  # 由 Rails 自动加载；这里不再重开全局类（官方插件规范禁止 monkeypatch）。


  require_relative 'lib/discourse_choujiang/gamification_points'
  require_relative 'lib/discourse_choujiang/participant_filter'
  require_relative 'app/controllers/discourse_choujiang/points_controller'
  require_relative 'app/controllers/discourse_choujiang/lotteries_controller'
  require_relative 'app/controllers/discourse_choujiang/participants_controller'
  require_relative 'app/controllers/discourse_choujiang/admin_controller'
  require_relative 'app/controllers/discourse_choujiang/admin_page_controller'
  require_relative 'app/services/discourse_choujiang/draw_execution_service'
  require_relative 'app/services/discourse_choujiang/draw_finalizer'
  require_relative 'app/services/discourse_choujiang/lottery_post_validator'
  require_relative 'jobs/auto_choujiang_draw'
  require_relative 'jobs/choujiang_orphan_cleanup'
  require_relative 'jobs/regular/execute_choujiang_draw'
  require_relative 'jobs/regular/choujiang_draw_failed'
  require_relative 'jobs/choujiang_draw_abandoned'

  add_to_class(:topic, :choujiang_draw_time) do
    @choujiang_draw_time ||=
      begin
        value = custom_fields[::Choujiang::TOPIC_DRAW_TIME_FIELD].to_s
        Time.find_zone("UTC").parse(value) if value.present?
      end
  end

  add_to_class(:topic, :choujiang_drawn) do
    return @choujiang_drawn if defined?(@choujiang_drawn)

    @choujiang_drawn = ActiveModel::Type::Boolean.new.cast(
      custom_fields[::Choujiang::TOPIC_DRAWN_FIELD]
    )
  end

  add_to_serializer(
    :topic_list_item,
    :choujiang_draw_time,
    include_condition: -> { SiteSetting.choujiang_enabled && object.choujiang_draw_time }
  ) { object.choujiang_draw_time }

  add_to_serializer(
    :topic_list_item,
    :choujiang_drawn,
    include_condition: -> { SiteSetting.choujiang_enabled && object.choujiang_draw_time }
  ) { object.choujiang_drawn }

  add_to_serializer(
    :topic_view,
    :choujiang_draw_time,
    include_condition: -> { SiteSetting.choujiang_enabled && object.topic.choujiang_draw_time }
  ) { object.topic.choujiang_draw_time }

  add_to_serializer(
    :topic_view,
    :choujiang_drawn,
    include_condition: -> { SiteSetting.choujiang_enabled && object.topic.choujiang_draw_time }
  ) { object.topic.choujiang_drawn }

  # 把参与人数和前 6 个头像直接放进 topic 响应，首屏不用再单独请求
  add_to_serializer(
    :topic_view,
    :choujiang_participants_count,
    include_condition: -> { SiteSetting.choujiang_enabled && object.topic.choujiang_draw_time }
  ) do
    record = ::ChoujiangRecord.find_by(topic_id: object.topic.id)
    record ? ::ChoujiangParticipant.where(choujiang_record_id: record.id).count : 0
  end

  add_to_serializer(
    :topic_view,
    :choujiang_sample_participants,
    include_condition: -> { SiteSetting.choujiang_enabled && object.topic.choujiang_draw_time }
  ) do
    record = ::ChoujiangRecord.find_by(topic_id: object.topic.id)
    next [] if record.nil?

    rows = ::ChoujiangParticipant
      .where(choujiang_record_id: record.id)
      .order(:id)
      .limit(6)
      .joins("INNER JOIN users ON users.id = choujiang_participants.user_id")
      .pluck("users.id", "users.username", "users.name", "choujiang_participants.winner")

    users = ::User.where(id: rows.map(&:first)).index_by(&:id)

    rows.filter_map do |(id, username, name, winner)|
      user = users[id]
      next if user.blank?

      {
        id: id,
        username: username,
        name: name,
        avatar_template: user.avatar_template,
        winner_rank: winner.to_i.positive? ? winner.to_i : nil,
      }
    end
  end

  # 1. 帖子创建钩子
  on(:post_created) do |post, opts, user|
    begin
      if post.post_number == 1
        ::Choujiang.refresh_and_reschedule(post)
      else
        ::Choujiang.sync_participant(post)
      end
    rescue => e
      Rails.logger.error("抽奖插件 post_created 出错: #{e.message}\n#{e.backtrace.first}")
    end
  end

  # 2. 帖子修改钩子
  on(:post_edited) do |post, topic, user|
    begin
      if post.post_number == 1
        ::Choujiang.refresh_and_reschedule(post)
      end
    rescue => e
      Rails.logger.error("抽奖插件 post_edited 出错: #{e.message}\n#{e.backtrace.first}")
    end
  end

  # 3. 帖子删除钩子
  on(:post_destroyed) do |post, opts, user|
    begin
      ::Choujiang.handle_post_destroyed(post)
    rescue => e
      Rails.logger.error("抽奖插件 post_destroyed 出错: #{e.message}")
    end
  end

  # 4. 帖子恢复钩子
  on(:post_recovered) do |post, opts, user|
    begin
      ::Choujiang.handle_post_recovered(post)
    rescue => e
      Rails.logger.error("抽奖插件 post_recovered 出错: #{e.message}")
    end
  end

  # 校验与计费走官方的回调注册接口，不重开 Post 类
  add_model_callback(:post, :before_save) do
    if SiteSetting.choujiang_enabled && !::Choujiang.internal_post_update?
      ::Choujiang.charge_edit_cost_before_save!(self)
    end
  end

  add_model_callback(:post, :after_save) do
    raw_changed =
      if respond_to?(:saved_change_to_raw?)
        saved_change_to_raw?
      elsif respond_to?(:previous_changes)
        previous_changes.key?("raw")
      end

    if raw_changed &&
         SiteSetting.choujiang_enabled &&
         !::Choujiang.internal_post_update? &&
         post_number == 1 &&
         ::Choujiang.lottery_raw?(raw)
      ::Choujiang.refresh_and_reschedule(self)
    end
  end

  validate(:post, :choujiang_lottery_edit_validator) do
    if (self.post_number.blank? || self.post_number == 1) &&
       SiteSetting.choujiang_enabled &&
       !::Choujiang.internal_post_update? &&
       ::Choujiang.raw_will_change_for_save?(self)
      ::Choujiang.validate_edit!(self)
    end
  end

  validate(:post, :choujiang_participation_validator) do
    if self.post_number != 1 &&
       self.topic_id &&
       SiteSetting.choujiang_enabled &&
       !::Choujiang.internal_post_update?
      if self.topic&.tags&.map(&:name)&.include?(SiteSetting.choujiang_tag)
        ::Choujiang.validate_participation!(self)
      end
    end
  end


  validate(:post, :choujiang_lottery_post_validator) do
    if (self.post_number.blank? || self.post_number == 1) &&
       SiteSetting.choujiang_enabled &&
       !::Choujiang.internal_post_update? &&
       ::Choujiang.lottery_raw?(self.raw)
      ::Choujiang.validate_lottery_post!(self)
    end
  end
end





