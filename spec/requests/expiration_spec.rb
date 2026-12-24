require "rails_helper"

RSpec.describe "Expiration", type: :request do
  it "gives back what nobody paid for" do
    id = running_campaign(limits: { uses: 5 })
    running_coupon(single_use: true)
    expired = reserve(cart(coupon: "WELCOME"), total: 7200)
    paid = reserve(cart, total: 8000)
    post_json("/v1/redemptions/#{paid[:id]}/confirm")

    expect(Redemptions::Expire.batch).to eq(0)
    travel(11.minutes) do
      expect([ Redemptions::Expire.batch, Redemptions::Expire.batch ]).to eq([ 1, 0 ])
      expect(limits_of(id)).to eq(uses: [ 0, 1 ])
      expect(get_json("/v1/redemptions/#{expired[:id]}")[:status]).to eq("expired")
      expect(reserve(cart(coupon: "WELCOME"), total: 7200)[:status]).to eq("reserved")
    end
  end

  it "confirms a late payment, and claims the coupon again" do
    running_campaign
    running_coupon(single_use: true)
    id = reserve(cart(coupon: "WELCOME"), total: 7200)[:id]
    travel(11.minutes) { Redemptions::Expire.batch }

    expect(post_json("/v1/redemptions/#{id}/confirm")[:status]).to eq("confirmed")
    expect(reserve(cart(coupon: "WELCOME"), total: 7200)[:code]).to eq("coupon_used")
  end

  it "leaves alone a reservation that is being confirmed", :committed do
    running_campaign(limits: { uses: 5 })
    id = reserve(cart, total: 8000)[:id]

    travel(11.minutes) do
      Redemptions::Redemption.transaction do
        Redemptions::Redemption.lock.find(id)
        expect(in_another_connection { Redemptions::Expire.batch }.value).to eq(0)
      end
    end
  end

  it "gives each reservation back once when many processes work together", :committed do
    campaign_id = running_campaign(limits: { uses: 100 })
    30.times { reserve(cart, total: 8000) }

    travel(11.minutes) do
      workers = Array.new(5) { in_another_connection { Array.new(10) { Redemptions::Expire.batch(size: 2) }.sum } }
      expect(workers.sum(&:value)).to eq(30)
    end
    expect(limits_of(campaign_id)).to eq(uses: [ 0, 0 ])
  end

  it "does not stop for a counter that someone changed by hand" do
    broken = running_campaign(limits: { uses: 5 })
    reserve(cart, total: 8000)
    sold = running_campaign(name: "Pens", limits: { uses: 5 }, offers: [ { kind: "percent", sku: "pen", percent_bps: 5000 } ])
    reserve(cart({ sku: "pen", unit_price: 100, quantity: 1 }), total: 50)
    run("UPDATE limits SET reserved = 0 WHERE campaign_id = '#{broken}'")

    travel(11.minutes) { expect([ Redemptions::Expire.batch, Redemptions::Expire.batch ]).to eq([ 1, 0 ]) }
    expect(limits_of(sold)).to eq(uses: [ 0, 0 ])
    expect(Redemptions::Redemption.where(status: "reserved").count).to eq(1)
  end
end
