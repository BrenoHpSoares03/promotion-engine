module Pricing
  BestOffer = Data.define(:line, :offer, :discount, :refusals) do
    def self.for(line, offers)
      # The id decides a tie, so the same cart always gets the same answer.
      ranked = offers.map { |offer| [ offer, offer.discount.discount_on(line.unit_price, line.quantity) ] }
                     .sort_by { |offer, discount| [ -discount, offer.id ] }
      useful, useless = ranked.partition { |_, discount| discount.positive? }
      (offer, discount), *others = useful

      refusals = others.map { |other, _| Refusal.new(id: other.id, sku: line.sku, reason: :better_offer) } +
                 useless.map { |other, _| Refusal.new(id: other.id, sku: line.sku, reason: :no_effect) }
      new(line:, offer:, discount: discount.to_i, refusals:)
    end

    def total = line.subtotal - discount
  end
end
