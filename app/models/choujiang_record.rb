# frozen_string_literal: true

class ::ChoujiangRecord < ActiveRecord::Base
  has_many(
    :participants,
    class_name: "ChoujiangParticipant",
    foreign_key: "choujiang_record_id",
    dependent: :destroy
  )
end
