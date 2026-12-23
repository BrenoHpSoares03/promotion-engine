module Pricing
  Coupon = Data.define(:id, :discount, :min_subtotal) do
    def initialize(id:, discount:, min_subtotal: 0)
      Whole.check!(min_subtotal:, at_least: 0)
      super
    end

    # The minimum is compared with the full price, so that an offer never makes a coupon stop working.
    def discount_on(subtotal, full_price:)
      return 0, :minimum_not_reached if full_price < min_subtotal

      amount = discount.discount_on(subtotal, 1)
      [ amount, (:no_effect if amount.zero?) ]
    end
  end
end
