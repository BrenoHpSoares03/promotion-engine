require "rails_helper"

RSpec.shared_examples "reservations at the same time" do |strategy|
  let(:store_id) { create_store }

  def campaign(sku: "sneakers", limits: {}, **attributes)
    Campaigns::Campaign.draft!(
      store_id:, name: sku, currency: "USD", limits:, **attributes,
      version: { starts_at: 1.day.ago, ends_at: 1.day.from_now, offers: [ { kind: "flash_price", sku:, price: 100 } ] }
    ).tap { it.publish!(1) }
  end

  def reserve(*skus, key: SecureRandom.uuid, customer_ref: SecureRandom.uuid, total: 100 * skus.size, **)
    cart = Pricing::Cart.new(skus.map { Pricing::Cart::Line.new(sku: it, unit_price: 1000, quantity: 1) })
    Redemptions::Reserve.new(store_id:, idempotency_key: key, cart:, currency: "USD", customer_ref:, total:, **).call.redemption.id
  rescue Redemptions::Refused => refused
    refused.code
  end

  # Starts everyone together and returns what each one got.
  def at_once(times)
    gate = Queue.new
    threads = Array.new(times) do |index|
      in_another_connection do
        gate.pop
        yield index
      end
    end
    times.times { gate << :go }
    threads.map(&:value)
  end

  # The counters have to match the reservations, whatever happened.
  def expect_counters_to_match
    wrong = run(<<~SQL)
      SELECT limits.id FROM limits
      LEFT JOIN limit_usages ON limit_usages.limit_id = limits.id
      LEFT JOIN redemptions ON redemptions.id = limit_usages.redemption_id
      WHERE strategy = 'counter'
      GROUP BY limits.id
      HAVING reserved <> coalesce(sum(amount) FILTER (WHERE redemptions.status = 'reserved'), 0)
          OR confirmed <> coalesce(sum(amount) FILTER (WHERE redemptions.status = 'confirmed'), 0)
    SQL
    wrong_rows = run(<<~SQL)
      SELECT limit_id FROM limit_units LEFT JOIN redemptions ON redemptions.id = redemption_id
      WHERE state <> coalesce(redemptions.status, 'free')
    SQL
    expect(wrong + wrong_rows).to be_empty
  end

  it "never sell more units than there are" do
    limit = campaign(limits: { units: [ { sku: "sneakers", max: 10, strategy: } ] }).limits.first
    results = at_once(25) { Array.new(4) { reserve("sneakers") } }.flatten

    expect(results.count(:sold_out)).to eq(90)
    expect(Campaigns::Limit.find(limit.id).reserved).to eq(10)
    expect_counters_to_match
  end

  it "make one reservation when the same request arrives 25 times" do
    campaign(limits: { uses: 100 })
    results = at_once(25) { reserve("sneakers", key: "order-1", customer_ref: "c1") }

    expect(results.uniq.size).to eq(1)
    expect(Redemptions::Redemption.count).to eq(1)
    expect_counters_to_match
  end

  it "keep the limit of a customer with many tabs open" do
    campaign(max_uses_per_customer: 2)
    results = at_once(20) { reserve("sneakers", customer_ref: "c1") }

    expect(results.count(:sold_out)).to eq(18)
    expect_counters_to_match
  end

  it "give units back and sell them again" do
    limit = campaign(limits: { units: [ { sku: "sneakers", max: 5, strategy: } ] }).limits.first
    stub_const("Redemptions::Limits::SOLD_OUT_FOR", 0.001.seconds)
    at_once(20) do
      5.times do
        id = reserve("sneakers")
        Redemptions::Settle.new(store_id, id).release unless id.is_a?(Symbol)
      end
    end

    expect(Campaigns::Limit.find(limit.id).left).to eq(5)
    expect_counters_to_match
  end

  it "use a coupon once" do
    coupons = Campaigns::Campaign.draft!(
      store_id:, name: "Coupon", currency: "USD",
      version: { starts_at: 1.day.ago, ends_at: 1.day.from_now, offers: [ { kind: "amount_off", amount_off: 100 } ] }
    )
    coupons.publish!(1)
    coupons.coupons.create!(store_id:, code: "ONLY-ONE", single_use: true)
    results = at_once(20) { reserve("pen", coupon: "ONLY-ONE", total: 900) }

    expect(results.count(:coupon_used)).to eq(19)
  end

  it "do not block each other in a circle when they use the same limits" do
    %w[a b c d].each { |sku| campaign(sku:, limits: { uses: 1000, units: [ { sku:, max: 1000, strategy: } ] }) }
    results = at_once(20) { |index| Array.new(5) { reserve(*%w[a b c d].rotate(index + it).first(3)) } }.flatten

    expect(results.grep(Symbol)).to be_empty
    expect_counters_to_match
  end

  it "let a payment and a cancellation decide only once" do
    campaign(limits: { uses: 100, units: [ { sku: "sneakers", max: 100, strategy: } ] })
    10.times do
      id = reserve("sneakers")
      at_once(2) do |index|
        settle = Redemptions::Settle.new(store_id, id)
        index.zero? ? settle.confirm : settle.release
      rescue Redemptions::Refused => refused
        refused.code
      end.then { expect(it.count(:already_settled)).to eq(1) }
    end
    expect_counters_to_match
  end

  it "leave nothing behind when the connection drops in the middle" do
    campaign(limits: { uses: 100 })
    allow(Redemptions::Limits).to receive(:take).and_wrap_original do |take, *arguments|
      take.call(*arguments)
      ActiveRecord::Base.connection.execute("SELECT pg_terminate_backend(pg_backend_pid())")
    end

    expect { in_another_connection { reserve("sneakers") }.value }.to raise_error(ActiveRecord::StatementInvalid)
    expect(Redemptions::Redemption.count).to eq(0)
    expect_counters_to_match
  end
end

RSpec.describe "Reservations at the same time", :committed do
  %w[counter rows].each do |strategy|
    context("with the strategy #{strategy}") { it_behaves_like "reservations at the same time", strategy }
  end
end
