module Campaigns
  # The price of a cart, with the reason for each discount that applied and each one that did not.
  class CartQuote
    # What a campaign gave to this cart, which is what its limits have to cover.
    Use = Data.define(:campaign_id, :discount, :units)

    attr_reader :coupon, :running

    delegate :subtotal, :discount, :total, to: :@price

    def initialize(cart, running:, currency:, coupon_code: nil, coupon: nil, coupon_problem: nil)
      @running = running
      @currency = currency
      applicable = running.coupon(coupon) if coupon
      coupon_problem ||= :not_running if coupon && !applicable

      @price = Pricing.quote(cart, catalog: running.catalog, coupon: applicable)
      @coupon_code = coupon_code
      @coupon = coupon if @price.coupon
      @coupon_problem = coupon_problem || @price.refusals.find { it.sku.nil? }&.reason
    end

    def uses
      by_campaign = Hash.new { |hash, id| hash[id] = { discount: 0, units: {} } }
      @price.lines.select(&:offer).each do |line|
        use = by_campaign[running.offer(line.offer.id)[:campaign_id]]
        use[:discount] += line.offer_discount
        use[:units][line.line.sku] = line.line.quantity
      end
      @price.lines.select { it.coupon_discount.positive? }.each do |line|
        use = by_campaign[coupon.campaign_id]
        use[:discount] += line.coupon_discount
        # Once, even if the campaign also gave the offer of the product.
        use[:units][line.line.sku] = line.line.quantity
      end
      by_campaign.map { |campaign_id, use| Use.new(campaign_id:, **use) }
    end

    def as_json(*)
      {
        currency: @currency, subtotal:, discount:, total:, estimate: running.estimate,
        lines: @price.lines.map { line_json(it) },
        coupon: ({ code: @coupon_code, applied: !coupon.nil?, reason: @coupon_problem } if @coupon_code)
      }
    end

    private

    def line_json(line)
      {
        sku: line.line.sku, quantity: line.line.quantity, subtotal: line.line.subtotal,
        offer: (offer_json(line.offer.id).merge(discount: line.offer_discount) if line.offer),
        coupon_discount: line.coupon_discount, total: line.total,
        refused: @price.refusals.select { it.sku == line.line.sku }
                       .map { offer_json(it.id).merge(reason: it.reason) }
      }
    end

    def offer_json(id) = { id:, campaign: running.offer(id)[:campaign] }
  end
end
