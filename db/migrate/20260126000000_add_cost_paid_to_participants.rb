# frozen_string_literal: true

class AddCostPaidToParticipants < ActiveRecord::Migration[7.0]
  def change
    return unless table_exists?(:choujiang_participants)
    return if column_exists?(:choujiang_participants, :cost_paid)

    add_column :choujiang_participants, :cost_paid, :integer, default: 0, null: false
  end
end
