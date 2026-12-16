# frozen_string_literal: true

class AddParticipationCostToChoujiangRecords < ActiveRecord::Migration[7.0]
  def change
    return unless table_exists?(:choujiang_records)
    return if column_exists?(:choujiang_records, :participation_cost)

    add_column :choujiang_records, :participation_cost, :integer, default: 0, null: false
  end
end
