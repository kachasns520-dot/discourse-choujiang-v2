# frozen_string_literal: true

# 开奖连续失败、重试耗尽后的收尾：把参与者的钱退回去，清掉记录，并在帖子里留一条说明。
module ::Jobs
  class ChoujiangDrawAbandoned < ::Jobs::Base
    def execute(args)
      topic_id = args[:topic_id].to_i
      return if topic_id <= 0

      record = ::ChoujiangRecord.find_by(topic_id: topic_id)
      return if record.nil? || record.drawn

      topic = ::Topic.with_deleted.find_by(id: topic_id)
      reason = args[:reason].to_s.presence || record.failure_reason.to_s.presence || "开奖失败"

      # 退款由 cleanup_undrawn_record 统一做（它本来就按 cost_paid 退），这里只统计金额用于提示
      refunded = ::ChoujiangParticipant.where(choujiang_record_id: record.id).sum(:cost_paid)
      ::Choujiang.cleanup_undrawn_record(topic_id)

      if topic.present? && !topic.deleted_at
        ::PostCreator.create!(
          ::Discourse.system_user,
          topic_id: topic.id,
          raw: ::Choujiang.stored_text("choujiang.notifications.draw_abandoned_reply", refunded: refunded),
        )
      end

      Rails.logger.warn(
        "[discourse-choujiang] draw abandoned for topic #{topic_id} (#{reason}), refunded #{refunded} points",
      )
    rescue StandardError => e
      Discourse.warn_exception(
        e,
        message: "[discourse-choujiang] draw abandoned cleanup failed",
        env: { topic_id: topic_id },
      )
    end
  end
end


