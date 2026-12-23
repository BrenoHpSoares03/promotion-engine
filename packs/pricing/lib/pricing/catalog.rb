module Pricing
  # The running offers by product and category, so that a cart only looks at the ones that it can use.
  class Catalog
    def initialize(offers)
      @by_sku = offers.select(&:sku).group_by(&:sku).freeze
      @by_category = offers.select(&:category).group_by(&:category).freeze
    end

    def offers_for(line) = @by_sku.fetch(line.sku, []) + @by_category.fetch(line.category, [])
  end
end
