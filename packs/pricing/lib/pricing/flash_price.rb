module Pricing
  FlashPrice = Data.define(:price) do
    def initialize(price:)
      Whole.check!(price:, at_least: 0)
      super
    end

    # The regular price may already be lower.
    def discount_on(unit_price, quantity) = [ unit_price - price, 0 ].max * quantity
  end
end
