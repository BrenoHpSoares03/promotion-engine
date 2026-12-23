module Reporting
  class CampaignStats < ActiveRecord::Base
    KINDS = {
      "redemption.reserved" => :reserved, "redemption.confirmed" => :confirmed,
      "redemption.released" => :released, "redemption.expired" => :expired
    }.freeze
    COLUMNS = [ *KINDS.values, :discount ].freeze
    KEPT_FOR = 30.days

    # Adding is the same in any order, so events of different partitions can mix. The totals and the ids of the counted
    # events are saved together, so an event that arrives again changes nothing.
    def self.count(events)
      return if events.empty?

      transaction do
        fresh = new_ids(events.map(&:id))
        rows = totals(events.uniq(&:id).select { fresh.include?(it.id) })
        next if rows.empty?

        # Sorted, so that two consumers do not lock the same rows in opposite orders.
        upsert_all(rows.sort_by { [ it[:campaign_id], it[:minute] ] }, unique_by: %i[campaign_id minute],
                   on_duplicate: Arel.sql(COLUMNS.map { "#{it} = campaign_stats.#{it} + excluded.#{it}" }.join(", ")))
      end
    end

    # Kafka keeps events for less than this, so older ids cannot come back.
    def self.forget_old_events(size: 5_000)
      connection.exec_delete(sanitize_sql([ <<~SQL, KEPT_FOR.ago, size ]))
        DELETE FROM consumed_events WHERE id IN (SELECT id FROM consumed_events WHERE consumed_at < ? LIMIT ?)
      SQL
    end

    def self.report(campaign_id, since:)
      rows = where(campaign_id:, minute: since..).order(:minute)
      {
        totals: COLUMNS.zip(where(campaign_id:).pick(*COLUMNS.map { Arel.sql("coalesce(sum(#{it}), 0)::bigint") })).to_h,
        minutes: rows.map { it.slice(:minute, *COLUMNS) }
      }
    end

    def self.new_ids(ids)
      connection.select_values(sanitize_sql([ <<~SQL, ids ])).to_set
        INSERT INTO consumed_events (id) SELECT unnest(ARRAY[?]::uuid[]) ORDER BY 1 ON CONFLICT DO NOTHING RETURNING id
      SQL
    end
    private_class_method :new_ids

    def self.totals(events)
      rows = Hash.new do |hash, (campaign_id, minute)|
        hash[[ campaign_id, minute ]] = { campaign_id:, minute:, **COLUMNS.to_h { [ it, 0 ] } }
      end
      events.each do |event|
        column = KINDS[event.kind] or next
        event.uses.each do |campaign_id, discount|
          row = rows[[ campaign_id, event.occurred_at.beginning_of_minute ]]
          row[column] += 1
          row[:discount] += discount if column == :confirmed
        end
      end
      rows.values
    end
    private_class_method :totals
  end
end
