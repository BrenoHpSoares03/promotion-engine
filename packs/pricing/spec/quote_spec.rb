require_relative "pricing_helper"

RSpec.describe Pricing do
  it "runs without Rails" do
    expect([ defined?(Rails), defined?(ActiveSupport), defined?(ActiveRecord) ]).to all(be_nil)
  end

  it "applies the best offer of each product and then the coupon" do
    result = quote(
      [ line("shirt", 5000, 2, category: "clothes"), line("sneakers", 20_000) ],
      offers: [ offer("shirts", percent(2000), category: "clothes"), offer("flash", flash(15_000), sku: "sneakers") ],
      coupon: coupon(percent(1000), min_subtotal: 10_000)
    )

    expect(result).to have_attributes(subtotal: 30_000, discount: 9300, total: 20_700, refusals: [])
    expect(result.coupon.id).to eq("coupon")
    expect(result.lines.map { [ it.line.sku, it.offer.id, it.offer_discount, it.coupon_discount, it.total ] }).to eq(
      [ [ "shirt", "shirts", 2000, 800, 7200 ], [ "sneakers", "flash", 5000, 1500, 13_500 ] ]
    )
  end

  it "charges the full price without offers" do
    result = quote([ line("mug", 1000, 2) ], offers: [ offer("other", percent(1000), sku: "plate") ])

    expect(result).to have_attributes(total: 2000, coupon: nil, refusals: [])
    expect(result.lines.first.offer).to be_nil
  end

  it "accepts an empty cart" do
    expect(quote([]).total).to eq(0)
  end

  it "explains why each offer was left out" do
    result = quote(
      [ line("mug", 1000, 2, category: "home") ],
      offers: [
        offer("three", buy_pay(3, 2), sku: "mug"), offer("ten", percent(1000), category: "home"),
        offer("half", percent(5000), sku: "mug")
      ]
    )

    expect(result.lines.first.offer.id).to eq("half")
    expect(result.refusals.map(&:to_h)).to contain_exactly(
      { id: "ten", sku: "mug", reason: :better_offer }, { id: "three", sku: "mug", reason: :no_effect }
    )
  end

  it "explains why the coupon was left out" do
    below = quote([ line("mug", 999) ], coupon: coupon(percent(1000), min_subtotal: 1000))
    free = quote([ line("mug", 999) ], offers: [ offer("free", percent(10_000), sku: "mug") ], coupon: coupon(amount(100)))

    expect([ below, free ].map { [ it.coupon, it.refusals.map(&:reason) ] }).to eq(
      [ [ nil, [ :minimum_not_reached ] ], [ nil, [ :no_effect ] ] ]
    )
  end

  it "compares the coupon's minimum with the full price" do
    result = quote([ line("mug", 1000) ], offers: [ offer("half", percent(5000), sku: "mug") ],
                                         coupon: coupon(amount(100), min_subtotal: 1000))

    expect(result.total).to eq(400)
  end

  it "gives the cents left by the rounding to the parts that lost most to it" do
    expect(Pricing::Allocation.split(100, [ 333, 333, 334 ])).to eq([ 33, 33, 34 ])
    expect(Pricing::Allocation.split(2, [ 1, 1, 1 ])).to eq([ 1, 1, 0 ])
  end
end
