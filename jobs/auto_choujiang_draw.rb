# frozen_string_literal: true

module ::Jobs
  class AutoChoujiangDraw < ::Jobs::Scheduled
    every 5.minutes

    def execute(args)
      return unless SiteSetting.choujiang_enabled?

      scope = ::ChoujiangRecord
        .where(drawn: false)
        .where("draw_time <= ?", Time.current)
      scope = scope.where("COALESCE(failure_count, 0) < ?", 3) if ::ChoujiangRecord.column_names.include?("failure_count")

      scope.find_each do |record|
        Jobs.enqueue(
          :execute_choujiang_draw,
          topic_id: record.topic_id,
          scheduled_time: record.draw_time.to_i
        )
      end
    rescue StandardError => e
      Discourse.warn_exception(
        e,
        message: "[discourse-choujiang] Auto draw scheduler failed"
      )
    end
  end
end
