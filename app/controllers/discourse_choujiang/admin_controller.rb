# frozen_string_literal: true

module DiscourseChoujiang
  class AdminController < ::ApplicationController
    requires_plugin DiscourseChoujiang::PLUGIN_NAME
    before_action :ensure_staff

    def index
      records = ::ChoujiangRecord.order(draw_time: :desc).limit(200)

      render json: {
        success: true,
        lotteries: records.map { |record| summary(record) },
      }
    end

    def draw
      record = ::ChoujiangRecord.find_by(topic_id: params[:topic_id].to_i)
      return render json: { success: false, error: "record_not_found" }, status: 404 if record.nil?

      if record.drawn
        return render json: { success: false, error: "already_drawn" }, status: 422
      end

      record.update!(failure_count: 0) if record.respond_to?(:failure_count=)
      ::Jobs::ExecuteChoujiangDraw.new.execute(
        topic_id: record.topic_id,
        scheduled_time: record.draw_time.to_i,
      )
      record.reload

      render json: {
        success: true,
        drawn: record.drawn,
        failure_reason: record.respond_to?(:failure_reason) ? record.failure_reason : nil,
        winners: ::ChoujiangParticipant
          .where(choujiang_record_id: record.id)
          .where.not(winner: nil)
          .order(:winner)
          .joins("INNER JOIN users ON users.id = choujiang_participants.user_id")
          .pluck("users.username"),
      }
    end

    private

    def summary(record)
      topic = ::Topic.with_deleted.find_by(id: record.topic_id)
      participants = ::ChoujiangParticipant.where(choujiang_record_id: record.id)

      {
        topic_id: record.topic_id,
        title: topic&.title,
        topic_url: topic ? "/t/#{topic.id}" : nil,
        draw_time: record.draw_time&.iso8601,
        drawn: !!record.drawn,
        drawn_at: record.drawn_at&.iso8601,
        participants: participants.count,
        winners: participants.where.not(winner: nil).count,
        failure_count: record.failure_count.to_i,
        failure_reason: record.respond_to?(:failure_reason) ? record.failure_reason : nil,
      }
    end
  end
end
