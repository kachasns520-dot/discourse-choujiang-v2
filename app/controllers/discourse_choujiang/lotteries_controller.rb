# frozen_string_literal: true

module DiscourseChoujiang
  class LotteriesController < ::ApplicationController
    requires_plugin DiscourseChoujiang::PLUGIN_NAME

    DEFAULT_LIMIT = 30 unless const_defined?(:DEFAULT_LIMIT)
    MAX_LIMIT = 100 unless const_defined?(:MAX_LIMIT)
    EDITOR_BLOCK_RE =
      /\[choujiang(?<attrs>(?:\s+[^\s=]+\s*=\s*"[^"]*")*)\s*\]\s*(?<description>[\s\S]*?)\s*\[\/choujiang\]/i unless const_defined?(:EDITOR_BLOCK_RE)
    ATTRIBUTE_RE = /([A-Za-z0-9_-]+)\s*=\s*"((?:\\.|[^"\\])*)"/ unless const_defined?(:ATTRIBUTE_RE)

    before_action :ensure_logged_in, except: :schedule

    def index
      records =
        ::ChoujiangRecord
          .includes(:participants)
          .joins("INNER JOIN topics ON topics.id = choujiang_records.topic_id")
          .order("choujiang_records.draw_time DESC, choujiang_records.id DESC")
          .limit(limit_param)

      lotteries =
        records.filter_map do |record|
          topic = Topic.find_by(id: record.topic_id)
          next if topic.blank? || !guardian.can_see?(topic)

          summary_json(record, topic)
        end

      render json: { success: true, lotteries: lotteries }
    end

    # 分类页顶部的抽奖日程：只列还没开奖的，按开奖时间从近到远。
    # 与 index 的区别是排序方向与过滤条件，别混用，否则日程会把开过的抽奖也列出来。
    def schedule
      limit = [params[:limit].to_i, 1].max
      limit = [limit, MAX_LIMIT].min

      records =
        ::ChoujiangRecord
          .where(drawn: false)
          .where("draw_time > ?", Time.current)
          .joins("INNER JOIN topics ON topics.id = choujiang_records.topic_id")
          .where("topics.deleted_at IS NULL")
          .order("choujiang_records.draw_time ASC")
          .limit(limit * 4)

      if params[:category_id].present?
        ids = params[:category_id].to_s.split(",").filter_map { |v| Integer(v, exception: false) }
        records = records.where("topics.category_id IN (?)", ids) if ids.present?
      end

      lotteries =
        records.filter_map do |record|
          topic = Topic.find_by(id: record.topic_id)
          next if topic.blank? || !guardian.can_see?(topic)

          summary_json(record, topic)
        end

      render json: { success: true, lotteries: lotteries.first(limit) }
    end

    def show
      record = record_from_params
      raise Discourse::NotFound if record.blank?

      topic = Topic.find_by(id: record.topic_id)
      raise Discourse::NotFound if topic.blank? || !guardian.can_see?(topic)

      render json: { success: true, lottery: detail_json(record, topic) }
    end

    private

    def limit_param
      requested = params[:limit].to_i
      requested = DEFAULT_LIMIT if requested <= 0
      [requested, MAX_LIMIT].min
    end

    def record_from_params
      if params[:id].present?
        return nil unless params[:id].to_s.match?(/\A\d+\z/)

        return ::ChoujiangRecord.find_by(id: params[:id].to_i)
      end

      return nil unless params[:topic_id].to_s.match?(/\A\d+\z/)

      ::ChoujiangRecord.find_by(topic_id: params[:topic_id].to_i)
    end

    def summary_json(record, topic)
      {
        id: record.id,
        topic_id: record.topic_id,
        post_id: record.post_id,
        title: record.choujiang_title,
        prize: record.choujiang_prize,
        winner_count: record.winner_count.to_i,
        draw_time: record.draw_time&.iso8601,
        drawn: !!record.drawn,
        participants_count: record.participants.size,
        topic_title: topic.title,
        topic_url: topic.relative_url,
      }
    end

    def detail_json(record, topic)
      post = Post.find_by(id: record.post_id)
      parsed = parse_editor_block(post&.raw) || {}

      summary_json(record, topic).merge(
        name: parsed[:name].presence || record.choujiang_title,
        description: parsed[:description].presence || record.description.to_s,
        time_zone: parsed[:time_zone].presence,
        minimum_points: parsed[:minimum_points].to_i,
        participation_cost: parsed[:participation_cost].presence || record.participation_cost.to_i,
        image_url: parsed[:image_url].presence,
      )
    end

    def parse_editor_block(raw)
      match = String(raw || "").match(EDITOR_BLOCK_RE)
      return nil if match.blank?

      attrs = {}
      match[:attrs].scan(ATTRIBUTE_RE) do |name, value|
        attrs[name] = value.to_s.gsub(/\\"/, '"').gsub(/\\\\/, "\\")
      end

      {
        name: attrs["name"],
        prize: attrs["prize"],
        winners: attrs["winners"].to_i,
        time_zone: attrs["timeZone"],
        minimum_points: attrs["minimumPoints"].to_i,
        participation_cost: attrs["participationCost"].to_i,
        image_url: attrs["imageUrl"],
        description: match[:description].to_s.strip,
      }
    end
  end
end
