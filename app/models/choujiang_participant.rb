# frozen_string_literal: true

class ::ChoujiangParticipant < ActiveRecord::Base
  belongs_to :choujiang_record, class_name: "ChoujiangRecord"
end
