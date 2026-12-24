require_relative "e2e_helper"

RSpec.describe "A purchase" do
  it "goes from the quote to the report" do
    id = campaign(limits: { units: [ { sku:, max: 10 } ] })
    expect(quote.body).to include(total: 15_000, estimate: false)

    redemption = reserve
    expect(redemption.status).to eq(201)
    expect(call(:post, "/v1/redemptions/#{redemption[:id]}/confirm")[:status]).to eq("confirmed")

    expect(units(id)).to eq([ 0, 1 ])
    eventually { expect(totals(id)).to include(reserved: 1, confirmed: 1, discount: 5000) }
  end

  %w[counter rows].each do |strategy|
    it "sells exactly the units of a flash sale, with the strategy #{strategy}" do
      id = campaign(limits: { units: [ { sku:, max: 50, strategy: } ] })
      statuses = in_parallel(20, 400) { reserve.status }

      expect(statuses.tally).to eq(201 => 50, 409 => 350)
      expect(units(id)).to eq([ 50, 0 ])
      expect_counters_to_match
    end
  end

  # The containers were started with HOLD_SECONDS=15.
  it "gives the unit back when nobody pays" do
    id = campaign(limits: { units: [ { sku:, max: 1 } ] })
    first = reserve
    expect(reserve[:code]).to eq("sold_out")

    eventually { expect(call(:get, "/v1/redemptions/#{first[:id]}")[:status]).to eq("expired") }
    expect(reserve.status).to eq(201)
    eventually { expect(totals(id)).to include(expired: 1) }
  end

  it "creates coupons in the background" do
    id = campaign(offers: [ { kind: "percent", percent_bps: 1000 } ])
    batch = call(:post, "/v1/campaigns/#{id}/coupon_batches", { quantity: 12_000 })

    eventually { expect(call(:get, "/v1/coupon_batches/#{batch[:id]}")[:created]).to eq(12_000) }
  end
end
