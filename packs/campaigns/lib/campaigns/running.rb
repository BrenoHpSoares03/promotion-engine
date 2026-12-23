module Campaigns
  # The offers of a store that apply at one moment, in one currency.
  class Running
    COLUMNS = {
      id: "offers.id", kind: "offers.kind", sku: "offers.sku", category: "offers.category",
      min_subtotal: "offers.min_subtotal", percent_bps: "offers.percent_bps", amount_off: "offers.amount_off",
      buy_quantity: "offers.buy_quantity", pay_quantity: "offers.pay_quantity", price: "offers.price",
      campaign_id: "campaigns.id", campaign: "campaigns.name", currency: "campaigns.currency",
      starts_at: "campaign_versions.starts_at", ends_at: "campaign_versions.ends_at"
    }.freeze

    SHARED = StaleCache.new("running_offers", fresh_for: 5.seconds)
    # Building the tables for a thousand campaigns takes longer than pricing a cart, so each process keeps them.
    BUILT = Concurrent::Map.new
    BUILT_FOR = 1.second

    class << self
      # Exact, for a reservation. Reads only what this cart can use, and not every campaign of the store.
      def for_cart(store_id, currency, cart, coupon: nil)
        for_products = Offer.where(sku: cart.lines.map(&:sku)).or(Offer.where(category: cart.lines.filter_map(&:category)))
        for_coupon = Offer.where(sku: nil, category: nil, campaign_version_id: Version.where(campaign_id: coupon.campaign_id)) if coupon
        rows = [ for_products, for_coupon ].compact.flat_map { load(store_id, it) }
        new(rows, currency, Time.current)
      end

      # Up to a few seconds old, for a quote.
      def from_cache(store_id, currency, now: Time.current)
        built_at, tables = BUILT[store_id]
        unless built_at && (now - built_at).between?(0, BUILT_FOR)
          rows, estimate = SHARED.fetch(store_id) { load(store_id) }.deconstruct
          tables = Concurrent::Map.new { |map, name| map[name] = new(rows, name, now, estimate:) }
          BUILT[store_id] = [ now, tables ]
        end
        tables[currency]
      end

      def forget(store_id)
        BUILT.delete(store_id)
        SHARED.delete(store_id)
      end

      private

      def load(store_id, offers = Offer.all)
        rows = offers.joins("JOIN campaign_versions ON campaign_versions.id = offers.campaign_version_id")
                    .joins("JOIN campaigns ON campaigns.id = campaign_versions.campaign_id")
                    .where(campaigns: { store_id: })
                    .where("campaign_versions.status = 'published' AND campaign_versions.ends_at > now()")
                    .pluck(*COLUMNS.values.map { Arel.sql(it) })
        rows.map { COLUMNS.keys.zip(it).to_h }
      end
    end

    attr_reader :catalog, :estimate

    def initialize(rows, currency, now, estimate: false)
      rows = rows.select { it[:currency] == currency && it[:starts_at] <= now && now < it[:ends_at] }
      for_carts, for_products = rows.partition { it[:sku].nil? && it[:category].nil? }

      @rows = rows.index_by { it[:id] }
      @cart_offers = for_carts.index_by { it[:campaign_id] }
      @catalog = Pricing::Catalog.new(for_products.map do |row|
        Pricing::Offer.new(id: row[:id], sku: row[:sku], category: row[:category], discount: discount(row))
      end)
      @estimate = estimate
    end

    def offer(id) = @rows.fetch(id)

    # The discount that the campaign of this coupon gives to the cart, or nil if it is not running.
    def coupon(record)
      row = @cart_offers[record.campaign_id] or return
      Pricing::Coupon.new(id: record.id, discount: discount(row), min_subtotal: row[:min_subtotal])
    end

    private

    def discount(row) = Offer::DISCOUNTS.fetch(row[:kind]).call(row)
  end
end
