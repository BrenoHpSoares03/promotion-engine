# Loads the calculation by itself. If it ever needs Rails or the database, these tests fail.
require "simplecov"
SimpleCov.start do
  enable_coverage :branch
  root File.expand_path("..", __dir__)
  coverage_dir File.expand_path("../../../coverage/pricing", __dir__)
  skip "/spec/"
  minimum_coverage line: 100, branch: 100
end

require "zeitwerk"
loader = Zeitwerk::Loader.new
loader.push_dir(File.expand_path("../lib", __dir__))
loader.setup
loader.eager_load

module PricingHelpers
  def line(sku, unit_price, quantity = 1, category: nil)
    Pricing::Cart::Line.new(sku:, unit_price:, quantity:, category:)
  end

  def offer(id, discount, **target) = Pricing::Offer.new(id:, discount:, **target)
  def percent(bps) = Pricing::PercentOff.new(bps:)
  def amount(amount) = Pricing::AmountOff.new(amount:)
  def buy_pay(buy, pay) = Pricing::BuyXPayY.new(buy:, pay:)
  def flash(price) = Pricing::FlashPrice.new(price:)
  def coupon(discount, min_subtotal: 0) = Pricing::Coupon.new(id: "coupon", discount:, min_subtotal:)

  def quote(lines, offers: [], coupon: nil)
    Pricing.quote(Pricing::Cart.new(lines), catalog: Pricing::Catalog.new(offers), coupon:)
  end
end

RSpec.configure do |config|
  config.order = :random
  Kernel.srand config.seed
  config.disable_monkey_patching!
  config.include PricingHelpers
end
