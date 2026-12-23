module Pricing
  # In hundredths of a percent: 1250 is 12.5%. A fraction of a cent is not discounted.
  PercentOff = Data.define(:bps) do
    def initialize(bps:)
      Whole.check!(bps:, at_least: 1, at_most: 10_000)
      super
    end

    def discount_on(unit_price, quantity) = unit_price * quantity * bps / 10_000
  end
end
