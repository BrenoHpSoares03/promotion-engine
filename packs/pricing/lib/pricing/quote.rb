module Pricing
  Quote = Data.define(:lines, :coupon, :refusals) do
    def subtotal = lines.sum { |line| line.line.subtotal }
    def discount = lines.sum(&:discount)
    def total = subtotal - discount
  end

  Quote::Line = Data.define(:line, :offer, :offer_discount, :coupon_discount) do
    def discount = offer_discount + coupon_discount
    def total = line.subtotal - discount
  end
end
