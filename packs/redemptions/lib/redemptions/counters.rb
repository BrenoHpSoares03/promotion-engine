module Redemptions
  # A limit is one row with a maximum and two counters: reserved and confirmed.
  #
  # Checking and counting happen in one statement, so there is no moment between them for another request to use. Rows
  # are always locked in the order of their ids, so two reservations never wait for each other in a circle.
  module Counters
    class << self
      def take(redemption_id, usages)
        execute(<<~SQL, redemption_id:, limit_ids: array(usages.map(&:limit_id)), amounts: array(usages.map(&:amount)))
          WITH wanted AS (
            SELECT * FROM unnest(:limit_ids::uuid[], :amounts::bigint[]) AS wanted (limit_id, amount)
          ), locked AS MATERIALIZED (
            SELECT id FROM limits WHERE id IN (SELECT limit_id FROM wanted) ORDER BY id FOR NO KEY UPDATE
          ), taken AS (
            UPDATE limits SET reserved = reserved + amount
            FROM wanted JOIN locked ON locked.id = wanted.limit_id
            WHERE limits.id = wanted.limit_id AND reserved + confirmed + amount <= max
            RETURNING limits.id, amount
          )
          INSERT INTO limit_usages (redemption_id, limit_id, amount) SELECT :redemption_id, id, amount FROM taken
          RETURNING limit_id
        SQL
      end

      def confirm(redemption_id) = move([ redemption_id ], reserved: -1, confirmed: 1)
      def release(redemption_ids) = move(redemption_ids, reserved: -1, confirmed: 0)

      def confirm_again(redemption_id) = move([ redemption_id ], reserved: 0, confirmed: 1)

      # The first use by a customer creates the row that counts the next ones.
      def create_for_customer(campaign_ids, customer_ref)
        execute(<<~SQL, campaign_ids: array(campaign_ids), customer_ref:)
          INSERT INTO limits (campaign_id, kind, customer_ref, max)
          SELECT id, 'uses_per_customer', :customer_ref, max_uses_per_customer FROM campaigns
          WHERE id = ANY (:campaign_ids::uuid[]) AND max_uses_per_customer IS NOT NULL
          ORDER BY id
          ON CONFLICT ON CONSTRAINT limits_one_of_each DO NOTHING
          RETURNING id
        SQL
      end

      private

      # Returns the limits that had room for the change.
      def move(redemption_ids, reserved:, confirmed:)
        execute(<<~SQL, redemption_ids: array(redemption_ids), to_reserved: reserved, to_confirmed: confirmed)
          WITH used AS (
            SELECT limit_id, sum(amount)::bigint AS amount
            FROM limit_usages JOIN limits ON limits.id = limit_id AND strategy = 'counter'
            WHERE redemption_id = ANY (:redemption_ids::uuid[]) GROUP BY limit_id
          ), locked AS MATERIALIZED (
            SELECT id FROM limits WHERE id IN (SELECT limit_id FROM used) ORDER BY id FOR NO KEY UPDATE
          )
          UPDATE limits
          SET reserved = reserved + amount * :to_reserved, confirmed = confirmed + amount * :to_confirmed
          FROM used JOIN locked ON locked.id = used.limit_id
          WHERE limits.id = used.limit_id AND reserved + confirmed + amount * (:to_reserved + :to_confirmed) <= max
          RETURNING limits.id
        SQL
      end

      def execute(...) = Statement.execute(...)
      def array(values) = Statement.array(values)
    end
  end
end
