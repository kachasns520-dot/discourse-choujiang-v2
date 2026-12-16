# frozen_string_literal: true

module DiscourseChoujiang
  class LotteryPostValidator
    def self.call(post)
      new(post).call
    end

    def initialize(post)
      @post = post
    end

    def call
      info = ::Choujiang.parse_choujiang_info(post)

      if info&.dig(:parse_error) == :duplicate_blocks
        add_error("choujiang.errors.duplicate_lottery_block")
        return nil
      end

      if info.blank? || info[:draw_time].blank?
        add_error("choujiang.errors.invalid_draw_time_format")
        return nil
      end

      add_error("choujiang.errors.name_required") if info[:title].blank?
      add_error("choujiang.errors.prize_required") if info[:prize].blank?
      add_error("choujiang.errors.invalid_winner_count") if info[:winners].to_i < 1

      if info[:draw_time] <= Time.current
        add_error("choujiang.errors.draw_time_must_be_future")
      end

      # 时区写错不静默使用默认值，直接拒绝
      raw_tz = info[:time_zone].to_s.strip
      if raw_tz.present?
        begin
          TZInfo::Timezone.get(raw_tz)
        rescue StandardError
          add_error("choujiang.errors.invalid_time_zone")
        end
      end

      # 开始时间是必填项；新建时不能选过去（编辑旧帖允许，它的开始时间本来就过了）
      if info[:start_time].blank?
        add_error("choujiang.errors.start_time_required")
      elsif @post.new_record? && info[:start_time] < Time.current - 5.minutes
        add_error("choujiang.errors.start_time_in_past")
      elsif info[:start_time] >= info[:draw_time]
        add_error("choujiang.errors.start_time_after_draw_time")
      end

      validate_limits(info)
      validate_image_url(info)
      validate_creator_permissions(info)
      validate_category_permission
      validate_lottery_tag_permission
      validate_creator_balance if creator_charge_required?

      info
    end

    private

    attr_reader :post

    def add_error(key, **opts)
      message = I18n.t(key, **opts)
      return if post.errors[:base].include?(message)

      post.errors.add(:base, message)
    end

    def creator_charge_required?
      return false unless SiteSetting.choujiang_creator_cost.to_i > 0
      return true if post.topic_id.blank?

      !::ChoujiangRecord.exists?(topic_id: post.topic_id)
    end

    def validate_creator_permissions(info)
      return unless SiteSetting.respond_to?(:choujiang_staff_only_create)
      return unless SiteSetting.choujiang_staff_only_create

      user = post.user || User.find_by(id: post.user_id.presence || post.last_editor_id)
      return if user&.staff?
      return if user_allowed_by_group?(user)

      add_error(group_allow_list.present? ? "choujiang.errors.group_create_not_allowed" : "choujiang.errors.staff_only_create")
    end

    def validate_category_permission
      allowed_ids = allowed_category_ids
      return if allowed_ids.empty?

      category_id = post.topic&.category_id
      return if category_id.blank?
      return if category_id.present? && allowed_ids.include?(category_id.to_i)

      add_error("choujiang.errors.category_create_not_allowed")
    end

    def validate_lottery_tag_permission
      required_tag = SiteSetting.choujiang_tag
      return if required_tag.blank?
      return if post.topic&.tags&.map(&:name)&.include?(required_tag)

      user = post.user || User.find_by(id: post.user_id.presence || post.last_editor_id)
      return if user.blank?
      return if post.topic.blank?
      return if Guardian.new(user).can_tag?(post.topic)

      add_error("choujiang.errors.lottery_tag_not_allowed", tag: required_tag)
    end

    def user_allowed_by_group?(user)
      return false if user.blank?

      values = group_allow_list
      return false if values.empty?

      group_ids = values.filter_map { |value| Integer(value, exception: false) }.select(&:positive?)
      group_names = values.reject { |value| Integer(value, exception: false) }.map(&:downcase)
      scope = ::Group.joins(:group_users).where(group_users: { user_id: user.id })
      id_match = group_ids.present? && scope.where(id: group_ids).exists?
      name_match = group_names.present? && scope.where("LOWER(groups.name) IN (?)", group_names).exists?
      id_match || name_match
    end

    def group_allow_list
      return [] unless SiteSetting.respond_to?(:choujiang_allowed_create_groups)

      split_setting(SiteSetting.choujiang_allowed_create_groups)
    end

    def allowed_category_ids
      return [] unless SiteSetting.respond_to?(:choujiang_allowed_create_category_ids)

      ids =
        split_setting(SiteSetting.choujiang_allowed_create_category_ids)
        .filter_map { |value| Integer(value, exception: false) }
        .select(&:positive?)
        .uniq
      return [] if ids.empty?

      Category.where(id: ids).pluck(:id)
    end

    def split_setting(value)
      value.to_s.split(/[|,\n]/).map(&:strip).reject(&:blank?)
    end

    # 图片地址只允许站内相对路径与 http(s)，不允许 javascript:/data: 这类协议。
    # 卡片会把它拼进 <img src> 与 <a href>，不能只靠前端过滤。
    def validate_image_url(info)
      url = info[:image_url].to_s.strip
      return if url.blank?
      return if url.start_with?("/")
      return if url.match?(%r{\Ahttps?://}i)

      add_error("choujiang.errors.invalid_image_url")
    end

    def validate_limits(info)
      max_winners = SiteSetting.respond_to?(:choujiang_max_winners) ? SiteSetting.choujiang_max_winners.to_i : 100
      max_entry_cost = SiteSetting.respond_to?(:choujiang_max_participation_cost) ? SiteSetting.choujiang_max_participation_cost.to_i : 10_000
      max_minimum_points = SiteSetting.respond_to?(:choujiang_max_minimum_points) ? SiteSetting.choujiang_max_minimum_points.to_i : 1_000_000

      if max_winners > 0 && info[:winners].to_i > max_winners
        add_error("choujiang.errors.winner_count_too_high", max: max_winners)
      end

      if max_entry_cost >= 0 && info[:participation_cost].to_i > max_entry_cost
        add_error("choujiang.errors.participation_cost_too_high", max: max_entry_cost)
      end

      if max_minimum_points >= 0 && info[:minimum_points].to_i > max_minimum_points
        add_error("choujiang.errors.minimum_points_too_high", max: max_minimum_points)
      end
    end

    def validate_creator_balance
      cost = SiteSetting.choujiang_creator_cost.to_i
      user_id = post.user_id.presence || post.last_editor_id
      return if ::DiscourseChoujiang::GamificationPoints.can_afford?(user_id, cost)

      add_error("choujiang.errors.insufficient_creator_balance", cost: cost)
    end
  end
end
