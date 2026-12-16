# frozen_string_literal: true

module ::Choujiang
  INTERNAL_POST_UPDATE_KEY = :discourse_choujiang_internal_post_update unless const_defined?(:INTERNAL_POST_UPDATE_KEY)
  LEGACY_DRAWN_TITLE_PREFIXES = ["【已开奖】", "[Drawn] "].freeze unless const_defined?(:LEGACY_DRAWN_TITLE_PREFIXES)
  PARTICIPANTS_CHANNEL_PREFIX = "/discourse-choujiang/participants".freeze unless const_defined?(:PARTICIPANTS_CHANNEL_PREFIX)
  LEGACY_LOTTERY_MARKER = "[抽奖]".freeze unless const_defined?(:LEGACY_LOTTERY_MARKER)
  TOPIC_DRAW_TIME_FIELD = "choujiang_draw_time".freeze unless const_defined?(:TOPIC_DRAW_TIME_FIELD)
  TOPIC_DRAWN_FIELD = "choujiang_drawn".freeze unless const_defined?(:TOPIC_DRAWN_FIELD)
  EDITOR_LOTTERY_OPEN_RE = /\[choujiang\b[^\]]*\]/i unless const_defined?(:EDITOR_LOTTERY_OPEN_RE)
  EDITOR_LOTTERY_BLOCK_RE =
    /\[choujiang((?:\s+[^\s=]+\s*=\s*"[^"]*")*)\s*\]\s*(.*)\s*\[\/choujiang\]/im unless const_defined?(:EDITOR_LOTTERY_BLOCK_RE)
  EDITOR_LOTTERY_ATTR_RE = /([A-Za-z][A-Za-z0-9_]*)\s*=\s*"((?:\\.|[^"\\])*)"/.freeze unless const_defined?(:EDITOR_LOTTERY_ATTR_RE)

  def self.site_time_zone(explicit_time_zone = nil)
    time_zone_name = explicit_time_zone.presence || SiteSetting.choujiang_timezone
    ActiveSupport::TimeZone[time_zone_name].presence || Time.zone
  end

  def self.storage_locale
    SiteSetting.default_locale.presence || I18n.default_locale
  end

  def self.stored_text(key, **opts)
    I18n.with_locale(storage_locale) { I18n.t(key, **opts) }
  end

  def self.participants_channel(topic_id)
    "#{PARTICIPANTS_CHANNEL_PREFIX}/#{topic_id.to_i}"
  end

  def self.publish_participants_update(topic_id, action)
    return if topic_id.blank? || !defined?(MessageBus)

    DB.after_commit do
      MessageBus.publish(
        participants_channel(topic_id),
        {
          topic_id: topic_id.to_i,
          action: action.to_s,
        }
      )
    end
  rescue => e
    Rails.logger.warn("[discourse-choujiang] Failed to publish participants update for topic_id=#{topic_id}: #{e.class} #{e.message}")
  end

  def self.sync_topic_list_fields(topic_id, record)
    return if topic_id.blank?

    topic = ::Topic.find_by(id: topic_id)
    return unless topic

    if record&.draw_time
      topic.custom_fields[TOPIC_DRAW_TIME_FIELD] = record.draw_time.utc.iso8601
      topic.custom_fields[TOPIC_DRAWN_FIELD] = !!record.drawn
    else
      topic.custom_fields.delete(TOPIC_DRAW_TIME_FIELD)
      topic.custom_fields.delete(TOPIC_DRAWN_FIELD)
    end

    topic.save_custom_fields
  rescue => e
    Rails.logger.warn("[discourse-choujiang] Failed to sync topic list fields for topic_id=#{topic_id}: #{e.class} #{e.message}")
  end

  def self.clear_topic_list_fields(topic_id)
    sync_topic_list_fields(topic_id, nil)
  end

  def self.parse_draw_time_string(value, explicit_time_zone = nil)
    normalized = String(value || "").strip.gsub("T", " ")
    return nil if normalized.blank?

    site_time_zone(explicit_time_zone).parse(normalized)&.utc
  rescue StandardError
    nil
  end

  def self.format_draw_time_for_post(value, explicit_time_zone = nil)
    time =
      case value
      when Time, ActiveSupport::TimeWithZone
        value
      else
        parse_draw_time_string(value, explicit_time_zone)
      end

    return "" if time.blank?

    time.in_time_zone(site_time_zone(explicit_time_zone)).strftime("%Y-%m-%d %H:%M")
  end

  def self.drawn_title(title)
    prefix = stored_text("choujiang.titles.drawn_prefix")
    return title if title.blank?
    return title if LEGACY_DRAWN_TITLE_PREFIXES.any? { |known| title.start_with?(known) }

    "#{prefix}#{title}"
  end

  def self.internal_post_update?
    Thread.current[INTERNAL_POST_UPDATE_KEY] == true
  end

  def self.with_internal_post_update
    previous = Thread.current[INTERNAL_POST_UPDATE_KEY]
    Thread.current[INTERNAL_POST_UPDATE_KEY] = true
    yield
  ensure
    Thread.current[INTERNAL_POST_UPDATE_KEY] = previous
  end

  def self.lottery_topic_tagged?(post)
    post&.topic&.tags&.map(&:name)&.include?(SiteSetting.choujiang_tag)
  end

  def self.lottery_record_for(post)
    return nil unless post&.topic_id.present?

    ::ChoujiangRecord.find_by(topic_id: post.topic_id)
  end

  def self.lottery_raw?(raw)
    raw = raw.to_s
    raw.include?(LEGACY_LOTTERY_MARKER) || editor_lottery_open_tags(raw).present?
  end

  def self.lottery_edit_subject?(post, record = nil)
    return false unless post&.post_number == 1
    return false unless SiteSetting.choujiang_enabled
    return false unless lottery_topic_tagged?(post)

    record ||= lottery_record_for(post)
    record.present? || lottery_raw?(post.raw)
  end

  def self.raw_will_change_for_save?(post)
    return post.will_save_change_to_raw? if post.respond_to?(:will_save_change_to_raw?)
    return post.raw_changed? if post.respond_to?(:raw_changed?)

    true
  end

  def self.refresh_and_reschedule(post)
    return unless SiteSetting.choujiang_enabled
    record = ::ChoujiangRecord.find_by(topic_id: post.topic_id)

    # 检查标签
    required_tag = SiteSetting.choujiang_tag
    ensure_lottery_tag_for_new_record(post, record, required_tag)
    post.topic.reload

    unless post&.topic&.tags&.map(&:name)&.include?(required_tag)
      cleanup_undrawn_record(post.topic_id)
      Rails.logger.info("抽奖插件：跳过排期，帖子缺少标签 '#{required_tag}'")
      return
    end

    record = refresh_choujiang_record(post)
    unless record && !record.drawn
      cleanup_undrawn_record(post.topic_id) unless record&.drawn
      Rails.logger.info("抽奖插件：无法创建记录或已开奖")
      return
    end

    if record.draw_time && record.draw_time > Time.current
      Rails.logger.info("抽奖插件：成功排期，时间为 #{record.draw_time}")
      Jobs.enqueue_at(record.draw_time, :execute_choujiang_draw, 
        topic_id: record.topic_id, 
        scheduled_time: record.draw_time.to_i
      )
    else
      Rails.logger.info("抽奖插件：无效的开奖时间或时间已过 (#{record.draw_time})")
    end
  end

  def self.ensure_lottery_tag_for_new_record(post, record, required_tag)
    return if record.present?
    return if required_tag.blank?
    return unless post&.post_number == 1
    return unless lottery_raw?(post.raw)
    return if post.topic&.tags&.map(&:name)&.include?(required_tag)

    user = post.user || ::User.find_by(id: post.user_id.presence || post.last_editor_id)
    guardian = ::Guardian.new(user)
    return unless guardian.can_tag?(post.topic)

    ::DiscourseTagging.tag_topic_by_names(post.topic, guardian, [required_tag], append: true)
    post.topic.save!
  rescue => e
    Rails.logger.warn("[discourse-choujiang] Failed to add lottery tag '#{required_tag}' to topic #{post.topic_id}: #{e.class} #{e.message}")
  end

  # 抽奖不再向 posts.raw 写 [event] 块：正文只保留作者自己写的内容。
  # 以前写块是为了让抽奖进 discourse-events 的日历，代价是 events 会拿发帖人权限做校验，
  # 普通用户删自己的抽奖帖会失败；现在抽奖用自己的一套（卡片 + 列表倒计时 + 日程块），
  # 与 events 完全解耦，也不再需要用户有建活动的权限。

  def self.refresh_choujiang_record(post)
    info = parse_choujiang_info(post)
    return nil unless info && info[:draw_time]
    return nil if info[:parse_error]

    record = nil
    persisted = false

    ::ChoujiangRecord.transaction do
      current_record = ::ChoujiangRecord.find_or_initialize_by(topic_id: post.topic_id)
      new_record = current_record.new_record?

      current_record.update!(
        post_id: post.id,
        user_id: post.user_id,
        choujiang_title: info[:title] || stored_text("choujiang.records.fallback_title"),
        choujiang_prize: info[:prize] || stored_text("choujiang.records.fallback_prize"),
        winner_count: info[:winners] || 1,
        draw_time: info[:draw_time],
        description: info[:description].presence || stored_text(
          "choujiang.records.summary",
          minimum_points: info[:minimum_points],
          participation_cost: info[:participation_cost]
        ),
        participation_cost: info[:participation_cost] || 0,
        creator_cost: SiteSetting.choujiang_creator_cost
      )

      if new_record && current_record.creator_cost > 0
        charged = ::DiscourseChoujiang::GamificationPoints.deduct_points_exact(
          post.user_id,
          current_record.creator_cost,
          description: stored_text("choujiang.point_descriptions.creator_charge")
        )

        unless charged
          Rails.logger.warn(
            "[discourse-choujiang] Failed to charge creator cost exactly for user #{post.user_id}; rolling back lottery creation."
          )
          raise ActiveRecord::Rollback
        end
      end

      record = current_record
      persisted = true
    end

    sync_topic_list_fields(post.topic_id, record) if persisted

    persisted ? record : nil
  end

  def self.editing_user_id(post, editor_user_id = nil)
    editor_user_id.presence ||
      (post.respond_to?(:acting_user) && post.acting_user&.id.presence) ||
      post.last_editor_id.presence ||
      post.user_id
  end

  def self.validate_edit!(post, editor_user_id = nil)
    return unless post&.post_number == 1
    return unless SiteSetting.choujiang_enabled
    return if internal_post_update?
    record = lottery_record_for(post)
    return unless lottery_edit_subject?(post, record)

    unless SiteSetting.choujiang_allow_edit
      post.errors.add(:base, I18n.t("choujiang.errors.edit_not_allowed"))
      return
    end

    if record&.drawn
      post.errors.add(:base, I18n.t("choujiang.errors.edit_not_allowed_after_draw"))
      return
    end

    cost = SiteSetting.choujiang_edit_cost.to_i
    return if cost <= 0

    payer_id = editing_user_id(post, editor_user_id)
    unless ::DiscourseChoujiang::GamificationPoints.can_afford?(payer_id, cost)
      post.errors.add(:base, I18n.t("choujiang.errors.insufficient_edit_balance", cost: cost))
    end
  end

  def self.charge_edit_cost_before_save!(post, editor_user_id = nil)
    return unless post&.persisted?
    return unless post&.post_number == 1
    return if internal_post_update?
    return unless raw_will_change_for_save?(post)

    record = lottery_record_for(post)
    return unless lottery_edit_subject?(post, record)

    unless SiteSetting.choujiang_allow_edit
      post.errors.add(:base, I18n.t("choujiang.errors.edit_not_allowed"))
      throw(:abort)
    end

    if record&.drawn
      post.errors.add(:base, I18n.t("choujiang.errors.edit_not_allowed_after_draw"))
      throw(:abort)
    end

    cost = SiteSetting.choujiang_edit_cost.to_i
    return if cost <= 0

    payer_id = editing_user_id(post, editor_user_id)
    charged = ::DiscourseChoujiang::GamificationPoints.deduct_points_exact(
      payer_id,
      cost,
      description: stored_text("choujiang.point_descriptions.edit_charge")
    )

    return if charged

    post.errors.add(:base, I18n.t("choujiang.errors.insufficient_edit_balance", cost: cost))
    throw(:abort)
  end

  def self.apply_edit_cost(post, editor_user = nil)
    return unless post&.post_number == 1
    return unless SiteSetting.choujiang_enabled
    return unless SiteSetting.choujiang_allow_edit
    record = lottery_record_for(post)
    return unless lottery_edit_subject?(post, record)

    return if record&.drawn

    cost = SiteSetting.choujiang_edit_cost.to_i
    return if cost <= 0

    payer_id = editing_user_id(post, editor_user&.id)

    charged = ::DiscourseChoujiang::GamificationPoints.deduct_points_exact(
      payer_id,
      cost,
      description: stored_text("choujiang.point_descriptions.edit_charge")
    )

    unless charged
      Rails.logger.warn(
        "[discourse-choujiang] Edit cost charge failed after validation for user #{payer_id} on topic #{post.topic_id}"
      )
    end
  end

  def self.cleanup_undrawn_record(topic_id)
    ::ChoujiangRecord.transaction do
      record = ::ChoujiangRecord.lock.find_by(topic_id: topic_id)
      return unless record && !record.drawn

      participants = ::ChoujiangParticipant.where(choujiang_record_id: record.id).order(:id).lock.to_a

      participants.each do |participant|
        if participant.cost_paid.to_i > 0
          ::DiscourseChoujiang::GamificationPoints.award_points!(
            participant.user_id,
            participant.cost_paid,
            description: stored_text("choujiang.point_descriptions.cancelled_refund"),
            idempotency_key: participation_refund_key(participant.id)
          )
        end
      end

      # 发起人费用在抽奖取消时一并退回，否则创建费只扣不退
      creator_cost = record.creator_cost.to_i
      if creator_cost > 0 && record.user_id.present?
        ::DiscourseChoujiang::GamificationPoints.award_points!(
          record.user_id,
          creator_cost,
          description: stored_text("choujiang.point_descriptions.creator_refund"),
          idempotency_key: "lottery-refund:creator:#{record.id}"
        )
      end

      participants.each(&:destroy!)
      record.destroy!
      clear_topic_list_fields(topic_id)
    end
  end

  def self.remove_legacy_winner_cost_lines(raw)
    String(raw || "").lines.reject { |line| line.match?(/\A\s*中奖成本\s*[:：]/) }.join
  end

  def self.handle_post_destroyed(post)
    return unless post

    if post.post_number == 1
      cleanup_undrawn_record(post.topic_id)
    else
      remove_participant(post)
    end
  end

  def self.handle_post_recovered(post)
    return unless post

    if post.post_number == 1
      refresh_and_reschedule(post)
    else
      sync_participant(post)
    end
  end

  def self.parse_choujiang_info(post)
    return nil if post.nil? || post.raw.blank?
    return nil unless lottery_raw?(post.raw)

    editor_info = parse_editor_choujiang_info(post.raw)
    return editor_info if editor_info

    info = {}
    if post.raw =~ /抽奖名称\s*[:：]\s*(.+)/ then info[:title] = $1.strip end
    if post.raw =~ /活动奖品\s*[:：]\s*(.+)/ then info[:prize] = $1.strip end
    if post.raw =~ /获奖人数\s*[:：]\s*(\d+)/ then info[:winners] = $1.to_i end
    
    info[:time_zone] =
      if post.raw =~ /(?:时区|timezone|time zone)\s*[:：]\s*([^\r\n]+)/i
        $1.strip
      else
        nil
      end

    if post.raw =~ /开奖时间\s*[:：]\s*([0-9\- T:]+)/
      time_str = $1.strip.gsub('T', ' ')
      begin
        info[:draw_time] = parse_draw_time_string(time_str, info[:time_zone])
      rescue
        info[:draw_time] = nil
      end
    end

    # 老格式（[抽奖] 行字段）之前没有开始时间。现在开始时间必填，
    # 老帖子没有就按「开奖前一小时」推，不要因此把存量的抽奖帖卡成非法。
    if post.raw =~ /开始时间\s*[:：]\s*([0-9\- T:]+)/
      begin
        info[:start_time] = parse_draw_time_string($1.strip.gsub('T', ' '), info[:time_zone])
      rescue
        info[:start_time] = nil
      end
    end

    if info[:start_time].blank? && info[:draw_time].present?
      info[:start_time] = info[:draw_time] - 1.hour
    end
    
    info[:minimum_points] = (post.raw =~ /最低积分\s*[:：]\s*(\d+)/) ? $1.to_i : 0
    info[:participation_cost] = (post.raw =~ /参与成本\s*[:：]\s*(\d+)/) ? $1.to_i : 0
    info[:card_template] = (post.raw =~ /(?:卡片模板|模板|template)\s*[:：]\s*([^\r\n]+)/i) ? $1.strip : nil
    # Creator cost is now a global setting, so we don't parse it from the post.
    info
  end

  def self.parse_editor_choujiang_info(raw)
    opening_tags = editor_lottery_open_tags(raw)
    return nil if opening_tags.empty?
    return { parse_error: :duplicate_blocks } if opening_tags.size > 1

    match = raw.match(EDITOR_LOTTERY_BLOCK_RE)
    return { parse_error: :invalid_editor_block } unless match

    attrs = parse_editor_lottery_attributes(match[1])
    info = {
      title: attrs["name"].to_s.strip,
      prize: attrs["prize"].to_s.strip,
      winners: Integer(attrs["winners"].to_s, exception: false),
      time_zone: attrs["timeZone"].presence,
      minimum_points: Integer(attrs["minimumPoints"].to_s, exception: false) || 0,
      participation_cost: Integer(attrs["participationCost"].to_s, exception: false) || 0,
      image_url: attrs["imageUrl"].to_s.strip.presence,
      description: match[2].to_s.strip,
    }

    draw_time = attrs["drawTime"].to_s.strip
    begin
      info[:draw_time] = draw_time.present? ? parse_draw_time_string(draw_time.tr("T", " "), info[:time_zone]) : nil
    rescue
      info[:draw_time] = nil
    end

    start_time = attrs["startTime"].to_s.strip
    if start_time.present?
      begin
        info[:start_time] = parse_draw_time_string(start_time.tr("T", " "), info[:time_zone])
      rescue
        info[:start_time] = nil
      end
    end

    info
  end

  def self.editor_lottery_open_tags(raw)
    raw.to_s.scan(EDITOR_LOTTERY_OPEN_RE).select do |tag|
      attrs = parse_editor_lottery_attributes(tag)
      attrs.key?("name") || attrs.key?("prize") || attrs.key?("drawTime")
    end
  end

  def self.parse_editor_lottery_attributes(raw_attrs)
    attrs = {}

    raw_attrs.to_s.scan(EDITOR_LOTTERY_ATTR_RE) do |key, value|
      attrs[key] = value.to_s.gsub(/\\"/, '"').gsub(/\\\\/, "\\")
    end

    attrs
  end

  # 扣费与退款必须成对、且能各自幂等：两边都以参与者行为准，
  # 这样「加入-删除-再加入」每次都要重新扣费，退款也只退一次。
  def self.participation_charge_key(participant_id)
    "lottery-entry:participant:#{participant_id}"
  end

  def self.participation_refund_key(participant_id)
    "lottery-refund:participant:#{participant_id}"
  end

  def self.sync_participant(post)
    return if post.post_number == 1
    return unless SiteSetting.choujiang_enabled
    return unless post&.topic&.tags&.map(&:name)&.include?(SiteSetting.choujiang_tag)

    record = ::ChoujiangRecord.find_by(topic_id: post.topic_id)
    return if !record || record.drawn
    return if record.user_id == post.user_id
    # 管理团队回复不计入参与、不扣积分
    return if staff_user?(post.user)

    # 使用事务防止并发重复扣分
    ChoujiangRecord.transaction do
      record = ::ChoujiangRecord.lock.find_by(id: record.id)
      return if !record || record.drawn

      # 检查是否已参与，防止重复扣分
      return if ::ChoujiangParticipant.exists?(choujiang_record_id: record.id, user_id: post.user_id)

      cost = record.participation_cost.to_i
      participant = ::ChoujiangParticipant.create!(
        choujiang_record_id: record.id,
        user_id: post.user_id,
        post_id: post.id,
        cost_paid: 0
      )

      if cost > 0
        charged = ::DiscourseChoujiang::GamificationPoints.deduct_points_exact(
          post.user_id,
          cost,
          description: stored_text("choujiang.point_descriptions.participation_charge"),
          idempotency_key: participation_charge_key(participant.id)
        )

        unless charged
          Rails.logger.warn(
            "[discourse-choujiang] User #{post.user_id} could not be charged exactly for lottery cost #{cost}; rolling back participation"
          )
          raise ActiveRecord::Rollback
        end

        participant.update!(cost_paid: cost)
      end

      publish_participants_update(record.topic_id, "joined")
    end
  end

  def self.remove_participant(post)
    participant = ::ChoujiangParticipant.find_by(post_id: post.id)
    return unless participant

    ::ChoujiangRecord.transaction do
      record = ::ChoujiangRecord.lock.find_by(id: participant.choujiang_record_id)
      return unless record

      participant = ::ChoujiangParticipant.lock.find_by(id: participant.id)
      return unless participant

      # 如果还没开奖，退还实际支付的积分 (cost_paid)
      if !record.drawn && participant.cost_paid > 0
        ::DiscourseChoujiang::GamificationPoints.award_points!(
          participant.user_id,
          participant.cost_paid,
          description: stored_text("choujiang.point_descriptions.participation_refund"),
          idempotency_key: participation_refund_key(participant.id)
        )
      end

      unless record.drawn
        participant.destroy
        publish_participants_update(record.topic_id, "removed")
      end
    end
  end

  # 修改：增加返回过滤信息
  def self.select_winners(topic, info)
    record = ::ChoujiangRecord.find_by(topic_id: topic.id)
    return [] if !record || record.drawn

    # 1. 初始候选人
    candidate_user_ids = ::ChoujiangParticipant.where(choujiang_record_id: record.id).pluck(:user_id).uniq
    candidate_user_ids.delete(topic.user_id) # 剔除发起人
    total_candidates = candidate_user_ids.size
    min_points_filtered = 0

    # 2. 积分过滤
    min_points = info[:minimum_points].to_i
    if min_points > 0
      final_candidates = ::DiscourseChoujiang::ParticipantFilter.filter_by_points_at_least(
        candidate_user_ids,
        min_points
      )
      min_points_filtered = candidate_user_ids.size - final_candidates.size
      candidate_user_ids = final_candidates
    end

    # 候选与过滤统计只写进开奖结果块，不覆盖作者填写的抽奖说明
    info[:total_candidates] = total_candidates
    info[:min_points_filtered] = min_points_filtered

    if candidate_user_ids.empty?
      return []
    end

    # 使用 SecureRandom 保证公平随机
    winners = []
    need = info[:winners]
    # 简单的洗牌算法，或者多次随机抽取
    # 为保证可测试性和安全性，使用 SecureRandom.random_number
    temp_candidates = candidate_user_ids.dup
    while winners.size < need && !temp_candidates.empty?
      winner_index = SecureRandom.random_number(temp_candidates.size)
      candidate_user_id = temp_candidates.delete_at(winner_index)

      winners << candidate_user_id
    end

    winners.each_with_index do |uid, idx|
      ::ChoujiangParticipant.where(choujiang_record_id: record.id, user_id: uid).update_all(winner: idx + 1)
    end
    winners
  end

  # 开奖只做两件事：改标题、发私信（私信在 DrawFinalizer#notify_winners）。
  # 不改首楼正文、不标记参与者的回帖，帖子保持作者原文，也不留编辑记录。
  def self.announce_winners(topic, winners, info)
    new_title = drawn_title(topic.title)
    topic.update!(title: new_title)
  end

  def self.staff_user?(user)
    user.present? && user.respond_to?(:staff?) && user.staff?
  end

  # 只有「第一次回复」才算报名。发起人、管理团队、已参与的用户都可以继续在帖子里正常回帖讨论，
  # 重复回复不会重复记录参与，也不会重复扣分。
  def self.validate_participation!(post)
    return if post&.post_number == 1

    record = ::ChoujiangRecord.find_by(topic_id: post.topic_id)
    return unless record && !record.drawn
    return if record.user_id == post.user_id
    return if staff_user?(post.user)
    return if ::ChoujiangParticipant.exists?(choujiang_record_id: record.id, user_id: post.user_id)

    info = parse_choujiang_info(post.topic.first_post) || {}
    min_pts = info[:minimum_points].to_i
    if min_pts > 0
      user_pts = ::DiscourseChoujiang::GamificationPoints.user_points(post.user_id)
      if user_pts < min_pts
        post.errors.add(:base, I18n.t("choujiang.errors.insufficient_points", min_pts: min_pts))
      end
    end

    cost = record.participation_cost.to_i
    if cost > 0 && !::DiscourseChoujiang::GamificationPoints.can_afford?(post.user_id, cost)
      post.errors.add(:base, I18n.t("choujiang.errors.insufficient_balance", cost: cost))
    end
  end

  def self.validate_lottery_post!(post)
    ::DiscourseChoujiang::LotteryPostValidator.call(post)
  end
end




