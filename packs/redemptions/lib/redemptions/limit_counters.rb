module Redemptions
  # Every limit is a row with a maximum and two counters: reserved and confirmed.
  #
  # Checking and counting happen in one statement, so there is no moment between them for another request to use. Rows
  # are always locked in the order of their ids, so two reservations never wait for each other in a circle.
  module LimitCounters
    Usage = Data.define(:limit_id, :amount)

    class << self
      # What a cart takes from each limit of the campaigns that it uses.
      def usages(uses, customer_ref)
        return [] if uses.empty?

        by_campaign = uses.index_by(&:campaign_id)
        create_customer_limits(by_campaign.keys, customer_ref)
        limits = Campaigns::Limit.where(campaign_id: by_campaign.keys, customer_ref: [ nil, customer_ref ])
                                 .pluck(:id, :campaign_id, :kind, :sku)
        limits.filter_map do |id, campaign_id, kind, sku|
          use = by_campaign.fetch(campaign_id)
          amount = { "budget" => use.discount, "units" => use.units[sku] }.fetch(kind, 1)
          Usage.new(limit_id: id, amount:) if amount.positive?
        end
      end

      def take(redemption_id, usages)
        return if usages.empty?

        taken = execute(<<~SQL, redemption_id:, limit_ids: array(usages.map(&:limit_id)), amounts: array(usages.map(&:amount)))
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
        sold_out!(usages.map(&:limit_id) - taken) if taken.size < usages.size
      end

      def confirm(redemption_id) = move([ redemption_id ], reserved: -1, confirmed: 1)
      def release(redemption_ids) = move(redemption_ids, reserved: -1, confirmed: 0)

      # For a reservation that expired and was paid after all.
      def confirm_again(redemption_id)
        missing = limit_ids_of(redemption_id) - move([ redemption_id ], reserved: 0, confirmed: 1)
        sold_out!(missing) if missing.any?
      end

      private

      # The first use by a customer creates the row that counts the next ones.
      def create_customer_limits(campaign_ids, customer_ref)
        execute(<<~SQL, campaign_ids: array(campaign_ids), customer_ref:)
          INSERT INTO limits (campaign_id, kind, customer_ref, max)
          SELECT id, 'uses_per_customer', :customer_ref, max_uses_per_customer FROM campaigns
          WHERE id = ANY (:campaign_ids::uuid[]) AND max_uses_per_customer IS NOT NULL
          ORDER BY id
          ON CONFLICT ON CONSTRAINT limits_one_of_each DO NOTHING
          RETURNING id
        SQL
      end

      # Returns the limits that had room for the change.
      def move(redemption_ids, reserved:, confirmed:)
        execute(<<~SQL, redemption_ids: array(redemption_ids), to_reserved: reserved, to_confirmed: confirmed)
          WITH used AS (
            SELECT limit_id, sum(amount)::bigint AS amount FROM limit_usages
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

      def limit_ids_of(redemption_id) = execute(<<~SQL, redemption_id:)
        SELECT limit_id FROM limit_usages WHERE redemption_id = :redemption_id
      SQL

      def sold_out!(limit_ids)
        limits = Campaigns::Limit.where(id: limit_ids).joins("JOIN campaigns ON campaigns.id = limits.campaign_id")
                                 .order(:id).pluck("campaigns.name", :kind, :sku)
        limits = limits.map { |campaign, kind, sku| { campaign:, limit: kind, sku: }.compact }
        raise Refused.new(:sold_out, "A promotion of this cart reached its limit", limits:)
      end

      def execute(sql, **binds)
        Campaigns::Limit.connection.exec_query(Campaigns::Limit.sanitize_sql([ sql, binds ])).rows.flatten
      end

      def array(values) = PG::TextEncoder::Array.new.encode(values)
    end
  end
end
