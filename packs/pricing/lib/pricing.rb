# Finds the lowest total for a cart. Every amount is an integer in the smallest unit of the currency, such as cents.
module Pricing
  # The best offer of each product also gives the best cart, because the total after the coupon never goes up when the
  # subtotal goes down. So there is no need to try every combination.
  def self.quote(cart, catalog:, coupon: nil)
    choices = cart.lines.map { |line| BestOffer.for(line, catalog.offers_for(line)) }
    refusals = choices.flat_map(&:refusals)

    after_offers = choices.map(&:total)
    coupon_discount = 0
    if coupon
      coupon_discount, reason = coupon.discount_on(after_offers.sum, full_price: cart.subtotal)
      refusals << Refusal.new(id: coupon.id, sku: nil, reason:) if reason
    end

    lines = choices.zip(Allocation.split(coupon_discount, after_offers)).map do |choice, share|
      Quote::Line.new(line: choice.line, offer: choice.offer, offer_discount: choice.discount, coupon_discount: share)
    end
    Quote.new(lines:, coupon: (coupon if coupon_discount.positive?), refusals:)
  end
end
