# frozen_string_literal: true

module ::Jobs
  class ExecuteChoujiangDraw < ::Jobs::Base
    def execute(args)
      ::DiscourseChoujiang::DrawExecutionService.call(
        topic_id: args[:topic_id],
        scheduled_time: args[:scheduled_time]
      )
    end
  end
end
