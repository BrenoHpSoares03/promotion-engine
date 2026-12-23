module Pricing
  AmountOff = Data.define(:amount) do
    def initialize(amount:)
      Whole.check!(amount:, at_least: 1)
      super
    end

    def discount_on(unit_price, quantity) = [ amount, unit_price ].min * quantity
  end
end
