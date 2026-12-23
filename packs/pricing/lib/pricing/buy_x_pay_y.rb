module Pricing
  # Units that do not complete a group pay the full price.
  BuyXPayY = Data.define(:buy, :pay) do
    def initialize(buy:, pay:)
      Whole.check!(pay:, at_least: 1)
      Whole.check!(buy:, at_least: pay + 1)
      super
    end

    def discount_on(unit_price, quantity) = quantity / buy * (buy - pay) * unit_price
  end
end
