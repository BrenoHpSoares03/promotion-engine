module Pricing
  # A discount is any object that answers discount_on(unit_price, quantity).
  Offer = Data.define(:id, :discount, :sku, :category) do
    def initialize(id:, discount:, sku: nil, category: nil)
      raise ArgumentError, "an offer is for one product or one category" unless [ sku, category ].one?
      super
    end
  end
end
