module Redemptions
  module Announce
    # One statement for any number of redemptions. The events of one redemption have the same key.
    def self.call(kind, redemption_ids)
      sql = <<~SQL
        INSERT INTO outbox_events (kind, key, request_id, data)
        SELECT ?, id, ?, jsonb_build_object(
          'redemption_id', id, 'store_id', store_id, 'currency', currency,
          'subtotal', subtotal, 'discount', discount, 'total', total, 'uses', uses
        )
        FROM redemptions WHERE id IN (?)
      SQL
      Redemption.connection.exec_update(Redemption.sanitize_sql([ sql, "redemption.#{kind}", Current.request_id, redemption_ids ]))
    end
  end
end
