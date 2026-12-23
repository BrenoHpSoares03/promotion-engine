require "rails_helper"

RSpec.describe "Quotes", type: :request do
  let(:shirts) { { sku: "shirt", category: "clothes", unit_price: 5000, quantity: 2 } }
  let(:sneakers) { { sku: "sneakers", unit_price: 20_000, quantity: 1 } }

  it "explains every discount" do
    running_campaign(name: "Clothes", offers: [ { kind: "percent", category: "clothes", percent_bps: 2000 } ])
    running_campaign(name: "Flash", offers: [
      { kind: "flash_price", sku: "sneakers", price: 15_000 }, { kind: "amount_off", sku: "sneakers", amount_off: 100 },
      { kind: "buy_x_pay_y", sku: "shirt", buy_quantity: 3, pay_quantity: 2 }
    ])
    running_coupon(min_subtotal: 10_000)

    quote = post_json("/v1/quotes", cart(shirts, sneakers, coupon: "welcome", customer_ref: "c1"))

    expect(quote).to include(
      currency: "USD", subtotal: 30_000, discount: 9300, total: 20_700, estimate: false,
      coupon: { code: "WELCOME", applied: true, reason: nil }
    )
    expect(quote[:lines]).to match([
      include(sku: "shirt", offer: include(campaign: "Clothes", discount: 2000), coupon_discount: 800, total: 7200,
              refused: [ include(campaign: "Flash", reason: "no_effect") ]),
      include(sku: "sneakers", offer: include(campaign: "Flash", discount: 5000), coupon_discount: 1500, total: 13_500,
              refused: [ include(campaign: "Flash", reason: "better_offer") ])
    ])
  end

  it "ignores drafts, other currencies and campaigns outside their period" do
    post_json("/v1/campaigns", campaign_body)
    running_campaign(currency: "BRL")
    running_campaign(starts_at: 1.hour.from_now)
    running_campaign(starts_at: 2.days.ago, ends_at: 1.day.ago)

    expect(post_json("/v1/quotes", cart)[:discount]).to eq(0)
  end

  it "starts a campaign on time, even from the cache" do
    running_campaign(starts_at: 1.hour.from_now)

    expect(post_json("/v1/quotes", cart)[:discount]).to eq(0)
    travel(61.minutes) { expect(post_json("/v1/quotes", cart)[:discount]).to eq(2000) }
  end

  it "tells why a coupon did not apply" do
    running_coupon(min_subtotal: 50_000)
    ended = running_coupon(code: "ENDED")
    post_json("/v1/campaigns/#{ended}/retire")

    reasons = %w[WELCOME ENDED NOTHING].map { post_json("/v1/quotes", cart(coupon: it, customer_ref: "c1")).dig(:coupon, :reason) }
    expect(reasons).to eq(%w[minimum_not_reached not_running unknown])
  end

  it "stops a customer who tries many codes, and nobody else" do
    running_coupon
    10.times { post_json("/v1/quotes", cart(coupon: "GUESS-#{it}", customer_ref: "guesser")) }

    post_json("/v1/quotes", cart(coupon: "WELCOME", customer_ref: "guesser"))
    expect(response).to have_http_status(:too_many_requests)
    expect(post_json("/v1/quotes", cart(coupon: "WELCOME", customer_ref: "c1"))[:coupon][:applied]).to be(true)
  end

  it "refuses the same product in two lines" do
    post_json("/v1/quotes", cart(shirts, shirts))

    expect(response).to have_http_status(:unprocessable_content)
    expect(answer[:errors]).to eq([ { pointer: "/lines", detail: "each product must be in one line" } ])
  end

  it "requires the customer to try a coupon" do
    post_json("/v1/quotes", cart(coupon: "WELCOME"))

    expect(response).to have_http_status(:unprocessable_content)
  end

  describe "when something is down" do
    it "answers without Redis" do
      running_campaign
      Campaigns::Running::BUILT.clear
      down = ActiveSupport::Cache::RedisCacheStore.new(url: "redis://127.0.0.1:1/0", reconnect_attempts: 0)
      allow(Rails).to receive(:cache).and_return(down)

      expect(post_json("/v1/quotes", cart(coupon: "NOTHING", customer_ref: "c1"))).to include(discount: 2000, estimate: false)
    end

    it "gives an estimate without PostgreSQL" do
      running_campaign
      running_coupon
      post_json("/v1/quotes", cart)

      travel(30.seconds) do
        database_down
        quote = post_json("/v1/quotes", cart(coupon: "WELCOME", customer_ref: "c1"))
        expect(quote).to include(discount: 2000, estimate: true, coupon: { code: "WELCOME", applied: false, reason: "unavailable" })
      end
    end

    it "says so without PostgreSQL and without a cached campaign" do
      key = store.last
      database_down
      post_json("/v1/quotes", cart, key:)

      expect(response).to have_http_status(:service_unavailable)
      expect(response.headers["Retry-After"]).to eq("1")
    end
  end
end
