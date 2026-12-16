# frozen_string_literal: true

class AddWinnerAndCreatorCostsToChoujiangRecords < ActiveRecord::Migration[7.0]
  def change
    return unless table_exists?(:choujiang_records)

    unless column_exists?(:choujiang_records, :winner_cost)
      add_column :choujiang_records, :winner_cost, :integer, default: 0, null: false
    end

    unless column_exists?(:choujiang_records, :creator_cost)
      add_column :choujiang_records, :creator_cost, :integer, default: 0, null: false
    end
  end
end
