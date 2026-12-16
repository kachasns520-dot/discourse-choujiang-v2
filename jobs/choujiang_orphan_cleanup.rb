# frozen_string_literal: true

module ::Jobs
  class ChoujiangOrphanCleanup < ::Jobs::Scheduled
    every 6.hours

    def execute(_args)
      return unless SiteSetting.choujiang_enabled?

      cleaned = 0

      ::ChoujiangRecord.where("created_at < ?", 1.day.ago).find_each do |record|
        topic = ::Topic.with_deleted.find_by(id: record.topic_id)

        if topic.blank?
          # 主题已被彻底删除：未开奖的先退款，再清理记录
          ::Choujiang.cleanup_undrawn_record(record.topic_id) unless record.drawn
          destroy_record(record)
          cleaned += 1
        elsif topic.deleted_at.present? && !record.drawn
          # 主题被删除但还没开奖：退款并清理。已开奖的记录保留做历史。
          ::Choujiang.cleanup_undrawn_record(record.topic_id)
          cleaned += 1
        end
      end

      if cleaned.positive?
        Rails.logger.info("[discourse-choujiang] orphan cleanup removed #{cleaned} lottery records")
      end
    rescue StandardError => e
      Discourse.warn_exception(e, message: "[discourse-choujiang] Orphan lottery cleanup failed")
    end

    private

    def destroy_record(record)
      ::ChoujiangRecord.transaction do
        ::ChoujiangParticipant.where(choujiang_record_id: record.id).delete_all
        record.destroy!
      end
    end
  end
end
