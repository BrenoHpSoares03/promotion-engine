module Redemptions
  # Everything that a cart uses up. Each limit is counted by one of two strategies, which answer the same calls.
  module Limits
    Usage = Data.define(:limit_id, :strategy, :amount)

    # The counters come last, because other customers wait for them. Nobody waits for the rows.
    STRATEGIES = { "rows" => UnitRows, "counter" => Counters }.freeze
    # How long a limit that ran out is remembered, to keep the crowd of a flash sale away from the database.
    SOLD_OUT_FOR = 1.second

    class << self
      # What a cart takes from each limit of the campaigns that it uses.
      def usages(uses, customer_ref)
        return [] if uses.empty?

        by_campaign = uses.index_by(&:campaign_id)
        Counters.create_for_customer(by_campaign.keys, customer_ref)
        limits = Campaigns::Limit.where(campaign_id: by_campaign.keys, customer_ref: [ nil, customer_ref ])
                                 .pluck(:id, :strategy, :campaign_id, :kind, :sku)
        limits.filter_map do |limit_id, strategy, campaign_id, kind, sku|
          use = by_campaign.fetch(campaign_id)
          amount = { "budget" => use.discount, "units" => use.units[sku] }.fetch(kind, 1)
          Usage.new(limit_id:, strategy:, amount:) if amount.positive?
        end
      end

      def refuse_if_sold_out(usages)
        ids = usages.map(&:limit_id)
        sold_out = ids.any? ? Rails.cache.read_multi(*ids.map { key(it) }).keys : []
        refuse(ids.select { sold_out.include?(key(it)) }) if sold_out.any?
      end

      def take(redemption_id, usages)
        taken = STRATEGIES.flat_map do |name, strategy|
          own = usages.select { it.strategy == name }
          own.any? ? strategy.take(redemption_id, own) : []
        end
        sold_out!(usages.map(&:limit_id) - taken) if taken.size < usages.size
      end

      def confirm(redemption_id) = STRATEGIES.each_value { it.confirm(redemption_id) }
      def release(redemption_ids) = STRATEGIES.each_value { it.release(redemption_ids) }

      # For a reservation that expired and was paid after all.
      def confirm_again(redemption_id)
        wanted = Campaigns::Limit.joins("JOIN limit_usages ON limit_usages.limit_id = limits.id")
                                 .where(limit_usages: { redemption_id: }).pluck(:id)
        missing = wanted - STRATEGIES.each_value.flat_map { it.confirm_again(redemption_id) }
        sold_out!(missing) if missing.any?
      end

      private

      def key(limit_id) = "sold_out:#{limit_id}"

      def sold_out!(limit_ids)
        Campaigns::Limit.where(id: limit_ids).select { it.left.zero? }
                        .each { Rails.cache.write(key(it.id), 1, expires_in: SOLD_OUT_FOR) }
        refuse(limit_ids)
      end

      def refuse(limit_ids)
        limits = Campaigns::Limit.where(id: limit_ids).joins("JOIN campaigns ON campaigns.id = limits.campaign_id")
                                 .order(:id).pluck("campaigns.name", :kind, :sku)
        limits = limits.map { |campaign, kind, sku| { campaign:, limit: kind, sku: }.compact }
        raise Refused.new(:sold_out, "A promotion of this cart reached its limit", limits:)
      end
    end
  end
end
