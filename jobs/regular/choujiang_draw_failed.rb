# frozen_string_literal: true

module ::Jobs
  class ChoujiangDrawFailed < ::Jobs::Base
    def execute(args)
      topic_id = args[:topic_id].to_i
      return if topic_id <= 0

      topic = ::Topic.with_deleted.find_by(id: topic_id)
      title = topic&.title.presence || "##{topic_id}"
      subject = I18n.t("choujiang.notifications.draw_failed_title")
      body = I18n.t(
        "choujiang.notifications.draw_failed_body",
        title: title,
        topic_id: topic_id,
        reason: args[:reason].to_s.presence || "-",
      )

      ::User.real.where(admin: true).find_each do |admin|
        ::PostCreator.create!(
          ::Discourse.system_user,
          target_usernames: admin.username,
          archetype: ::Archetype.private_message,
          subtype: ::TopicSubtype.system_message,
          title: subject,
          raw: body,
        )
      rescue StandardError => e
        Discourse.warn_exception(
          e,
          message: "[discourse-choujiang] Failed to notify admin about a failed draw",
          env: { admin: admin.username, topic_id: topic_id },
        )
      end
    end
  end
end
