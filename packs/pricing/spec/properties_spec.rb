require_relative "pricing_helper"

# Small random carts, compared with every possible choice. RSpec prints the seed that repeats a failure.
RSpec.describe "Any quote" do
  let(:random) { Random.new(RSpec.configuration.seed) }

  def random_discount
    case random.rand(4)
    when 0 then percent(random.rand(1..10_000))
    when 1 then amount(random.rand(1..60))
    when 2 then buy_pay(random.rand(2..4), 1)
    else flash(random.rand(0..60))
    end
  end

  def random_case
    lines = %w[a b c d].sample(random.rand(1..4), random:).map do |sku|
      line(sku, random.rand(0..60), random.rand(1..5), category: [ "x", "y", nil ].sample(random:))
    end
    offers = Array.new(random.rand(0..6)) do |id|
      target = random.rand(2).zero? ? { sku: %w[a b c d].sample(random:) } : { category: %w[x y].sample(random:) }
      offer(id.to_s, random_discount, **target)
    end
    cart_discount = random.rand(2).zero? ? percent(random.rand(1..10_000)) : amount(random.rand(1..200))
    coupon = coupon(cart_discount, min_subtotal: random.rand(0..300)) if random.rand(3).positive?
    [ lines, offers, coupon ]
  end

  def lowest_total(lines, offers, coupon)
    prices = lines.map do |line|
      usable = offers.select { it.sku == line.sku || (it.category && it.category == line.category) }
      [ line.subtotal ] + usable.map { line.subtotal - it.discount.discount_on(line.unit_price, line.quantity) }
    end
    totals = prices.first.product(*prices.drop(1)).map(&:sum)
    if coupon && lines.sum(&:subtotal) >= coupon.min_subtotal
      totals += totals.map { it - coupon.discount.discount_on(it, 1) }
    end
    totals.min
  end

  it "has the lowest total, adds up and does not depend on the order" do
    5000.times do
      lines, offers, coupon = random_case
      result = quote(lines, offers:, coupon:)
      example = [ lines, offers, coupon ].inspect

      expect(result.total).to eq(lowest_total(lines, offers, coupon)), example
      expect(result.lines.sum(&:total)).to eq(result.total), example
      expect(result.lines.map(&:total)).to all(be >= 0), example
      expect(result.lines.map(&:coupon_discount)).to all(be >= 0), example
      expect(quote(lines.shuffle(random:), offers: offers.shuffle(random:), coupon:).lines).to eq(result.lines), example
    end
  end
end
