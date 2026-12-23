module Pricing
  class Cart
    Line = Data.define(:sku, :category, :unit_price, :quantity) do
      def initialize(sku:, unit_price:, quantity:, category: nil)
        Whole.check!(unit_price:, at_least: 0)
        Whole.check!(quantity:, at_least: 1)
        super
      end

      def subtotal = unit_price * quantity
    end

    attr_reader :lines

    # Sorted, so that the order in which the store sends the products changes nothing, not even where a cent goes.
    def initialize(lines)
      @lines = lines.sort_by(&:sku).freeze
      raise ArgumentError, "each product must be in one line" if @lines.uniq(&:sku).size < @lines.size
    end

    def subtotal = lines.sum(&:subtotal)
  end
end
