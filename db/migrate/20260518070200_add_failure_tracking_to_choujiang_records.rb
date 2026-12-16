# frozen_string_literal: true

class AddFailureTrackingToChoujiangRecords < ActiveRecord::Migration[7.0]
  def change
    return unless table_exists?(:choujiang_records)

    add_column :choujiang_records, :failure_count, :integer, default: 0, null: false unless column_exists?(:choujiang_records, :failure_count)
    add_column :choujiang_records, :failed_at, :datetime unless column_exists?(:choujiang_records, :failed_at)
    add_column :choujiang_records, :failure_reason, :text unless column_exists?(:choujiang_records, :failure_reason)
  end
end
