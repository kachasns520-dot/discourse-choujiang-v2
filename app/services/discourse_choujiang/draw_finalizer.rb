# frozen_string_literal: true

module DiscourseChoujiang
  class DrawFinalizer
    def self.call(topic:, winners:, info:, notify: true)
      new(topic: topic, winners: winners, info: info, notify: notify).call
    end

    def self.notify_winners(topic:, winners:, info:)
      new(topic: topic, winners: winners, info: info, notify: true).notify_winners
    end

    def initialize(topic:, winners:, info:, notify: true)
      @topic = topic
      @winners = Array(winners)
      @info = info
      @notify = notify
    end

    def call
      notify_winners if notify
      apply_drawn_tag
      close_topic
    end

    attr_reader :info, :notify, :topic, :winners

    def notify_winners
      return if winners.empty?

      User.where(id: winners).find_each do |winner|
        PostCreator.create!(
          Discourse.system_user,
          target_usernames: winner.username,
          archetype: Archetype.private_message,
          subtype: TopicSubtype.system_message,
          title: ::Choujiang.stored_text("choujiang.notifications.winner_title"),
          raw: ::Choujiang.stored_text(
            "choujiang.notifications.winner_body",
            topic_title: topic.title,
            topic_url: topic.relative_url,
            prize: info[:prize]
          )
        )
      rescue StandardError => e
        Discourse.warn_exception(
          e,
          message: "[discourse-choujiang] Failed to notify winner",
          env: { topic_id: topic.id, winner_user_id: winner.id }
        )
      end
    end

    private

    def apply_drawn_tag
      drawn_tag = SiteSetting.choujiang_drawn_tag.presence || "抽奖结束"
      tag = Tag.find_or_create_by(name: drawn_tag)
      topic.tags << tag unless topic.tags.include?(tag)
    end

    def close_topic
      return if topic.closed?

      topic.update!(closed: true)
    end
  end
end
