# frozen_string_literal: true

module DiscourseChoujiang
  class ParticipantsController < ::ApplicationController
    requires_plugin DiscourseChoujiang::PLUGIN_NAME
    DEFAULT_LIMIT = 24 unless const_defined?(:DEFAULT_LIMIT)
    MAX_LIMIT = 100 unless const_defined?(:MAX_LIMIT)

    def index
      topic = Topic.find_by(id: params[:topic_id].to_i)
      raise Discourse::NotFound if topic.blank?
      raise Discourse::InvalidAccess.new unless guardian.can_see?(topic)

      record = ::ChoujiangRecord.find_by(topic_id: topic.id)
      participants = []
      count = 0

      if record
        base_scope = ::ChoujiangParticipant
          .where(choujiang_record_id: record.id)
          .joins("INNER JOIN users ON users.id = choujiang_participants.user_id")

        count = base_scope.count
        scope = base_scope
          .select(
            "choujiang_participants.user_id",
            "choujiang_participants.winner",
            "users.username",
            "users.name",
          )
          .order("choujiang_participants.id ASC")

        limit = ActiveModel::Type::Boolean.new.cast(params[:all]) ? MAX_LIMIT : DEFAULT_LIMIT
        participant_rows = scope.limit(limit).to_a
        users_by_id = User.where(id: participant_rows.map(&:user_id)).index_by(&:id)
        participants = participant_rows.map do |participant|
          user = users_by_id[participant.user_id]
          next if user.blank?

          {
            id: participant.user_id,
            username: participant.username,
            name: participant.name,
            avatar_template: user.avatar_template,
            winner_rank: participant.winner.to_i.positive? ? participant.winner.to_i : nil,
          }
        end.compact
      end

      render json: {
        success: true,
        topic_id: topic.id,
        participants_count: count,
        participants: participants,
      }
    end
  end
end
