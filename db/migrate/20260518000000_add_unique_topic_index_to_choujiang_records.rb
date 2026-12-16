# frozen_string_literal: true

class AddUniqueTopicIndexToChoujiangRecords < ActiveRecord::Migration[7.0]
  INDEX_NAME = "idx_choujiang_records_topic_unique"

  def up
    return unless table_exists?(:choujiang_records)

    deduplicate_records

    return if index_exists?(:choujiang_records, :topic_id, unique: true, name: INDEX_NAME)

    add_index :choujiang_records, :topic_id, unique: true, name: INDEX_NAME
  end

  def down
    return unless table_exists?(:choujiang_records)
    return unless index_exists?(:choujiang_records, :topic_id, name: INDEX_NAME)

    remove_index :choujiang_records, name: INDEX_NAME
  end

  private

  def deduplicate_records
    duplicate_topic_ids = select_values(<<~SQL)
      SELECT topic_id
      FROM choujiang_records
      GROUP BY topic_id
      HAVING COUNT(*) > 1
    SQL

    duplicate_topic_ids.each do |topic_id|
      ids =
        select_values(
          sanitize_sql_array(
            [
              "SELECT id FROM choujiang_records WHERE topic_id = ? ORDER BY drawn DESC, created_at ASC, id ASC",
              topic_id,
            ],
          ),
        )
      keep_id = ids.first
      duplicate_ids = ids.drop(1)
      next if keep_id.blank? || duplicate_ids.empty?

      raise_incompatible_duplicates!(topic_id, ids)
      raise_incompatible_participants!(topic_id, ids) if table_exists?(:choujiang_participants)

      duplicate_ids.each do |duplicate_id|
        if table_exists?(:choujiang_participants)
          execute(
            sanitize_sql_array(
              [
                <<~SQL,
                  UPDATE choujiang_participants
                  SET choujiang_record_id = ?
                  WHERE choujiang_record_id = ?
                    AND NOT EXISTS (
                      SELECT 1
                      FROM choujiang_participants existing
                      WHERE existing.choujiang_record_id = ?
                        AND existing.user_id = choujiang_participants.user_id
                    )
                SQL
                keep_id,
                duplicate_id,
                keep_id,
              ],
            ),
          )

          execute(
            sanitize_sql_array(
              [
                "DELETE FROM choujiang_participants WHERE choujiang_record_id = ?",
                duplicate_id,
              ],
            ),
          )
        end

        execute(
          sanitize_sql_array(
            [
              "DELETE FROM choujiang_records WHERE id = ?",
              duplicate_id,
            ],
          ),
        )
      end
    end
  end

  def raise_incompatible_duplicates!(topic_id, ids)
    rows =
      select_all(
        sanitize_sql_array(
          [
            <<~SQL,
              SELECT id, topic_id, user_id, post_id, choujiang_title, choujiang_prize,
                     winner_count, draw_time, participation_cost, winner_cost, creator_cost, drawn
              FROM choujiang_records
              WHERE id IN (?)
              ORDER BY id ASC
            SQL
            ids,
          ],
        ),
      ).to_a

    comparable_columns = rows.first.keys - ["id"]
    baseline = rows.first.slice(*comparable_columns)
    incompatible = rows.any? { |row| row.slice(*comparable_columns) != baseline }
    return unless incompatible

    raise ActiveRecord::IrreversibleMigration,
          "Duplicate choujiang_records for topic_id=#{topic_id} are not compatible; resolve record ids #{ids.join(", ")} manually"
  end

  def raise_incompatible_participants!(topic_id, record_ids)
    rows =
      select_all(
        sanitize_sql_array(
          [
            <<~SQL,
              SELECT id, choujiang_record_id, user_id, post_id, winner, cost_paid
              FROM choujiang_participants
              WHERE choujiang_record_id IN (?)
              ORDER BY user_id ASC, id ASC
            SQL
            record_ids,
          ],
        ),
      ).to_a

    rows.group_by { |row| row["user_id"] }.each do |user_id, participant_rows|
      next if participant_rows.length < 2

      comparable = participant_rows.map { |row| row.slice("post_id", "winner", "cost_paid") }.uniq
      next if comparable.length == 1

      participant_ids = participant_rows.map { |row| row["id"] }
      raise ActiveRecord::IrreversibleMigration,
            "Duplicate choujiang_participants for topic_id=#{topic_id}, user_id=#{user_id} are not compatible; resolve participant ids #{participant_ids.join(", ")} manually"
    end
  end

  def sanitize_sql_array(args)
    ActiveRecord::Base.send(:sanitize_sql_array, args)
  end
end
