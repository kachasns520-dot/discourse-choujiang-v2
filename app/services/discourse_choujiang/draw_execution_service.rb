# frozen_string_literal: true

module DiscourseChoujiang
  class DrawExecutionService
    ABANDON_AFTER_FAILURES = 3

    def self.call(topic_id:, scheduled_time:)
      new(topic_id: topic_id, scheduled_time: scheduled_time).call
    end

    def initialize(topic_id:, scheduled_time:)
      @topic_id = topic_id
      @scheduled_time = scheduled_time.to_i
    end

    def call
      result = nil
      current_record = nil

      ::ChoujiangRecord.transaction do
        current_record = ::ChoujiangRecord.lock.find_by(topic_id: topic_id)
        return if current_record.nil? || current_record.drawn
        return if retry_exhausted?(current_record)
        return if current_record.draw_time.to_i != scheduled_time

        topic = Topic.find_by(id: topic_id)
        unless topic&.first_post
          mark_draw_failure!(current_record, "missing topic or first post")
          return
        end

        info = ::Choujiang.parse_choujiang_info(topic.first_post)
        unless info
          mark_draw_failure!(current_record, "lottery block could not be parsed")
          return
        end

        winners = ::Choujiang.select_winners(topic, info)
        result = { topic: topic, winners: winners, info: info }

        announce_results(result)
        ::DiscourseChoujiang::DrawFinalizer.call(**result, notify: false)
        mark_draw_success!(current_record)
      end

      return unless result

      notify_winners(result)
      result
    rescue StandardError => e
      mark_draw_failure_after_rollback(current_record, e.message)
      raise
    end

    private

    attr_reader :scheduled_time, :topic_id

    def announce_results(result)
      ::Choujiang.announce_winners(result[:topic], result[:winners], result[:info])
    end

    def retry_exhausted?(record)
      record.respond_to?(:failure_count) && record.failure_count.to_i >= 3
    end

    def mark_draw_success!(record)
      attrs = { drawn: true, drawn_at: Time.current }
      attrs[:failure_count] = 0 if record.respond_to?(:failure_count=)
      attrs[:failed_at] = nil if record.respond_to?(:failed_at=)
      attrs[:failure_reason] = nil if record.respond_to?(:failure_reason=)
      record.update!(attrs)
      ::Choujiang.sync_topic_list_fields(record.topic_id, record)
    end

    def mark_draw_failure!(record, reason)
      return unless record

      record.failure_count = record.failure_count.to_i + 1 if record.respond_to?(:failure_count=)
      record.failed_at = Time.current if record.respond_to?(:failed_at=)
      record.failure_reason = reason.to_s.truncate(1000) if record.respond_to?(:failure_reason=)
      record.save! if record.changed?

      notify_admins_when_abandoned(record, reason)
    end

    # 重试次数用尽时通知管理员，避免抽奖默默失败
    def notify_admins_when_abandoned(record, reason)
      return unless record.respond_to?(:failure_count)
      return unless record.failure_count.to_i == ABANDON_AFTER_FAILURES

      ::Jobs.enqueue(
        :choujiang_draw_failed,
        topic_id: record.topic_id,
        reason: reason.to_s.truncate(300),
      )

      # 重试耗尽：退款并把抽奖撤掉，别让参与者的钱扣着
      ::Jobs.enqueue(
        :choujiang_draw_abandoned,
        topic_id: record.topic_id,
        reason: reason.to_s.truncate(300),
      )
    rescue StandardError => e
      Discourse.warn_exception(
        e,
        message: "[discourse-choujiang] Failed to enqueue draw failure alert",
        env: { topic_id: record.topic_id },
      )
    end

    def mark_draw_failure_after_rollback(record, reason)
      return unless record&.id

      fresh_record = ::ChoujiangRecord.find_by(id: record.id)
      return if fresh_record.nil? || fresh_record.drawn

      ::ChoujiangRecord.transaction do
        fresh_record.lock!
        mark_draw_failure!(fresh_record, reason)
      end
    rescue StandardError => failure_error
      Discourse.warn_exception(
        failure_error,
        message: "[discourse-choujiang] Failed to record draw failure",
        env: { topic_id: topic_id }
      )
    end

    def notify_winners(result)
      ::DiscourseChoujiang::DrawFinalizer.notify_winners(**result)
    rescue StandardError => e
      Discourse.warn_exception(
        e,
        message: "[discourse-choujiang] Failed to notify winners after draw",
        env: { topic_id: result[:topic].id }
      )
    end
  end
end


