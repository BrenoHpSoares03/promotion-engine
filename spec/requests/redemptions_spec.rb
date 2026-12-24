require "rails_helper"

RSpec.shared_examples "redemptions" do |strategy|
  let(:limits) { { uses: 2, budget: 5000, units: [ { sku: "shirt", max: 3, strategy: } ] } }
  let!(:campaign_id) { running_campaign(limits:) }

  it "holds the units, the budget and one use" do
    redemption = reserve(cart, total: 8000)

    expect(response).to have_http_status(:created)
    expect(redemption).to include(status: "reserved", total: 8000, discount: 2000, customer_ref: "c1")
    expect(Time.zone.parse(redemption[:expires_at])).to be_within(5.seconds).of(10.minutes.from_now)
    expect(limits_of(campaign_id)).to eq(uses: [ 1, 0 ], budget: [ 2000, 0 ], units: [ 2, 0 ])
    expect(get_json("/v1/redemptions/#{redemption[:id]}")).to eq(redemption)
  end

  it "puts the id of the request in the event" do
    reserve(cart, total: 8000)

    expect(JSON.parse(Events::Outbox.order(:id).last.to_message[:payload])["request_id"]).to eq(response.headers["X-Request-Id"])
  end

  it "confirms once, however many times it is asked" do
    id = reserve(cart, total: 8000)[:id]
    2.times { expect(post_json("/v1/redemptions/#{id}/confirm")[:status]).to eq("confirmed") }

    expect(limits_of(campaign_id)).to eq(uses: [ 0, 1 ], budget: [ 0, 2000 ], units: [ 0, 2 ])
    post_json("/v1/redemptions/#{id}/release")
    expect(answer).to include(code: "already_settled", status: 409, redemption_status: "confirmed")
  end

  it "gives everything back once, however many times it is asked" do
    id = reserve(cart, total: 8000)[:id]
    2.times { expect(post_json("/v1/redemptions/#{id}/release")[:status]).to eq("released") }

    expect(limits_of(campaign_id)).to eq(uses: [ 0, 0 ], budget: [ 0, 0 ], units: [ 0, 0 ])
    post_json("/v1/redemptions/#{id}/confirm")
    expect(response).to have_http_status(:conflict)
  end

  it "refuses the whole cart when a limit has no room, and names it" do
    reserve(cart, total: 8000)
    reserve(cart, total: 8000)

    expect(response).to have_http_status(:conflict)
    expect(answer).to include(code: "sold_out", limits: [ { campaign: "Black Friday", limit: "units", sku: "shirt" } ])
    expect(limits_of(campaign_id)).to eq(uses: [ 1, 0 ], budget: [ 2000, 0 ], units: [ 2, 0 ])
  end

  it "does not ask the database again right after the units ran out" do
    reserve(cart({ sku: "shirt", unit_price: 5000, quantity: 3 }), total: 12_000)
    reserve(cart, total: 8000)
    expect(Redemptions::Redemption).not_to receive(:insert_all)

    expect(reserve(cart, total: 8000)).to include(code: "sold_out", limits: [ include(limit: "units") ])
  end

  it "refuses a price that changed, and shows the new one" do
    reserve(cart, total: 9000)

    expect(response).to have_http_status(:conflict)
    expect(answer).to include(code: "price_changed", quote: include(total: 8000))
  end

  it "does not trust the cache" do
    post_json("/v1/quotes", cart)
    Campaigns::Version.where(campaign_id:).update_all(status: "retired")

    expect(reserve(cart, total: 8000)[:code]).to eq("price_changed")
  end

  it "answers a repeated request with the first answer, even after the campaign ended" do
    first = reserve(cart, total: 8000, key: "order-1")
    post_json("/v1/campaigns/#{campaign_id}/retire")

    expect(reserve(cart, total: 8000, key: "order-1")).to eq(first)
    expect(response).to have_http_status(:ok)
    expect(response.headers["Idempotent-Replayed"]).to eq("true")
  end

  it "refuses the same key for a different request" do
    reserve(cart, total: 8000, key: "order-1")
    reserve(cart, total: 8000, key: "order-1", customer: "c2")

    expect(response).to have_http_status(:unprocessable_content)
    expect(answer[:code]).to eq("idempotency_key_reused")
  end

  it "requires a key" do
    reserve(cart, total: 8000, key: "")

    expect(response).to have_http_status(:bad_request)
  end

  it "counts the uses of each customer" do
    id = running_campaign(max_uses_per_customer: 1, offers: [ { kind: "percent", sku: "mug", percent_bps: 5000 } ])
    mugs = cart({ sku: "mug", unit_price: 1000, quantity: 1 })

    expect(reserve(mugs, total: 500)[:status]).to eq("reserved")
    expect(reserve(mugs, total: 500)).to include(code: "sold_out", limits: [ include(limit: "uses_per_customer") ])
    expect(reserve(mugs, total: 500, customer: "c2")[:status]).to eq("reserved")
    expect(limits_of(id)).to eq({})
  end

  it "reserves a cart without any promotion" do
    expect(reserve(cart({ sku: "pen", unit_price: 100, quantity: 1 }), total: 100)[:status]).to eq("reserved")
  end

  it "belongs to one store" do
    id = reserve(cart, total: 8000)[:id]
    _, other_key = Campaigns::Store.create_with_key!("Other")
    post_json("/v1/redemptions/#{id}/confirm", key: other_key)

    expect(response).to have_http_status(:not_found)
  end

  it "asks the store to try again when PostgreSQL is down" do
    get_json("/v1/campaigns")
    database_down
    reserve(cart, total: 8000)

    expect(response).to have_http_status(:service_unavailable)
  end

  describe "with a single-use coupon" do
    before { running_coupon(single_use: true) }

    let(:with_coupon) { cart(coupon: "WELCOME") }

    it "is used by one reservation at a time" do
      id = reserve(with_coupon, total: 7200)[:id]
      expect(reserve(with_coupon, total: 7200, customer: "c2")[:code]).to eq("coupon_used")
      expect(limits_of(campaign_id)[:uses]).to eq([ 1, 0 ])

      post_json("/v1/redemptions/#{id}/release")
      expect(reserve(with_coupon, total: 7200, customer: "c2")[:status]).to eq("reserved")
    end
  end

  describe "when the payment arrives after the reservation expired" do
    let(:id) { reserve(cart, total: 8000)[:id] }

    before do
      Redemptions::Redemption.where(id:).update_all(status: "expired", settled_at: Time.current)
      Redemptions::Limits.release([ id ])
    end

    it "confirms if there is still room" do
      expect(post_json("/v1/redemptions/#{id}/confirm")[:status]).to eq("confirmed")
      expect(limits_of(campaign_id)).to eq(uses: [ 0, 1 ], budget: [ 0, 2000 ], units: [ 0, 2 ])
    end

    it "refuses if someone else took the units" do
      reserve(cart, total: 8000, customer: "c2")

      expect(post_json("/v1/redemptions/#{id}/confirm")).to include(code: "sold_out", limits: [ include(limit: "units") ])
      expect(limits_of(campaign_id)).to eq(uses: [ 1, 0 ], budget: [ 2000, 0 ], units: [ 2, 0 ])
      expect(get_json("/v1/redemptions/#{id}")[:status]).to eq("expired")
    end

    it "has nothing left to release" do
      expect(post_json("/v1/redemptions/#{id}/release")[:status]).to eq("expired")
      expect(limits_of(campaign_id)[:units]).to eq([ 0, 0 ])
    end
  end
end

# Whoever reserves cannot tell which strategy counts the units.
RSpec.describe "Redemptions", type: :request do
  %w[counter rows].each do |strategy|
    context("with the strategy #{strategy}") { it_behaves_like "redemptions", strategy }
  end

  it "keeps selling the last unit after a cart asked for too many" do
    %w[counter rows].each do |strategy|
      running_campaign(offers: [ { kind: "percent", sku: strategy, percent_bps: 2000 } ],
                       limits: { units: [ { sku: strategy, max: 1, strategy: } ] })
      line = ->(quantity) { cart({ sku: strategy, unit_price: 5000, quantity: }) }

      expect(reserve(line.(2), total: 8000)[:code]).to eq("sold_out")
      expect(reserve(line.(1), total: 4000)[:status]).to eq("reserved")
    end
  end

  it "gives a repeated request its reservation, even if it was refused while the first one finished" do
    id = running_campaign(limits: { units: [ { sku: "shirt", max: 2 } ] })
    allow(Redemptions::Limits).to receive(:refuse_if_sold_out).and_wrap_original do |original, *arguments|
      allow(Redemptions::Limits).to receive(:refuse_if_sold_out).and_call_original
      reserve(cart, total: 8000, key: "order-1")
      reserve(cart, total: 8000, key: "order-2")
      original.call(*arguments)
    end
    repeated = Redemptions::Reserve.new(
      store_id: store.first.id, idempotency_key: "order-1", currency: "USD", customer_ref: "c1", total: 8000,
      cart: Pricing::Cart.new([ Pricing::Cart::Line.new(sku: "shirt", unit_price: 5000, quantity: 2) ])
    ).call

    expect(repeated).to have_attributes(replayed: true, redemption: have_attributes(status: "reserved"))
    expect(limits_of(id)).to eq(units: [ 2, 0 ])
  end

  it "counts the units that a coupon discounted" do
    id = running_campaign(offers: [ { kind: "percent", percent_bps: 1000 } ], limits: { units: [ { sku: "shirt", max: 2 } ] })
    post_json("/v1/campaigns/#{id}/coupons", { code: "WELCOME", single_use: false })
    reserve(cart(coupon: "WELCOME"), total: 9000)

    expect(limits_of(id)).to eq(units: [ 2, 0 ])
    expect(reserve(cart(coupon: "WELCOME"), total: 9000)[:code]).to eq("sold_out")
  end
end
