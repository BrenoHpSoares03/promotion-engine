require "rails_helper"

RSpec.describe "Campaigns", type: :request do
  it "creates a draft with its limits" do
    body = campaign_body(max_uses_per_customer: 2, limits: { uses: 100, budget: 50_000, units: [ { sku: "shirt", max: 10 } ] })
    campaign = post_json("/v1/campaigns", body)

    expect(response).to have_http_status(:created)
    expect(campaign).to include(name: "Black Friday", max_uses_per_customer: 2)
    expect(campaign[:limits]).to eq([
      { kind: "budget", strategy: "counter", max: 50_000, reserved: 0, confirmed: 0 },
      { kind: "units", sku: "shirt", strategy: "counter", max: 10, reserved: 0, confirmed: 0 },
      { kind: "uses", strategy: "counter", max: 100, reserved: 0, confirmed: 0 }
    ])
    expect(campaign[:versions]).to match([ include(number: 1, status: "draft") ])
    expect(campaign[:versions].first[:offers]).to match([ include(kind: "percent", sku: "shirt", percent_bps: 2000) ])
  end

  it "changes a published campaign with a new version" do
    id = running_campaign
    post_json("/v1/campaigns/#{id}/versions", campaign_body[:version])
    campaign = post_json("/v1/campaigns/#{id}/publish", { version: 2 })

    expect(campaign[:versions].map { it[:status] }).to eq(%w[retired published])
  end

  it "does not publish a version twice" do
    id = running_campaign
    post_json("/v1/campaigns/#{id}/publish", { version: 1 })

    expect(response).to have_http_status(:conflict)
    expect(answer[:code]).to eq("not_a_draft")
  end

  it "ends a campaign" do
    id = running_campaign

    expect(post_json("/v1/campaigns/#{id}/retire")[:versions].first[:status]).to eq("retired")
    expect(post_json("/v1/quotes", cart)[:total]).to eq(10_000)
  end

  it "lists the newest first, in pages, without a query for each one" do
    ids = Array.new(3) { post_json("/v1/campaigns", campaign_body)[:id] }
    queries = 0
    counter = ->(event) { queries += 1 unless event.payload[:name] == "SCHEMA" }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { get_json("/v1/campaigns") }

    expect(answer[:campaigns].map { it[:id] }).to eq(ids.reverse)
    expect(queries).to be <= 5
    expect(get_json("/v1/campaigns?before=#{ids[1]}")[:campaigns].map { it[:id] }).to eq([ ids[0] ])
  end

  it "hides the campaigns of other stores" do
    id = running_campaign
    _, other_key = Campaigns::Store.create_with_key!("Other")

    get_json("/v1/campaigns/#{id}", key: other_key)
    expect(response).to have_http_status(:not_found)
    expect(post_json("/v1/quotes", cart, key: other_key)[:discount]).to eq(0)
  end

  it "accepts each coupon code once" do
    id = running_coupon
    post_json("/v1/campaigns/#{id}/coupons", { code: "WELCOME", single_use: true })

    expect(response).to have_http_status(:conflict)
  end

  it "requires the key of a store" do
    [ "wrong", "" ].each do |key|
      get_json("/v1/campaigns", key:)
      expect(response).to have_http_status(:unauthorized)
    end
  end

  {
    "an unknown field" => { discount: 1 },
    "a float" => { offers: [ { kind: "amount_off", sku: "shirt", amount_off: 9.9 } ] },
    "a value that belongs to another kind" => { offers: [ { kind: "percent", sku: "shirt", percent_bps: 1, price: 1 } ] },
    "a product and a category" => { offers: [ { kind: "percent", sku: "shirt", category: "clothes", percent_bps: 1 } ] },
    "a kind without its value" => { offers: [ { kind: "flash_price", sku: "shirt" } ] },
    "a date that is not one" => { starts_at: "tomorrow" },
    "an end before the start" => { starts_at: 1.day.from_now, ends_at: 1.day.ago },
    "two offers for the cart" => { offers: [ { kind: "percent", percent_bps: 1 }, { kind: "percent", percent_bps: 2 } ] },
    "paying for more than is bought" => { offers: [ { kind: "buy_x_pay_y", sku: "shirt", buy_quantity: 2, pay_quantity: 3 } ] },
    "a minimum for a product" => { offers: [ { kind: "percent", sku: "shirt", percent_bps: 1, min_subtotal: 100 } ] },
    "too many rows" => { limits: { units: [ { sku: "shirt", max: 100_001, strategy: "rows" } ] } },
    "too many rows in all" => { limits: { units: %w[a b].map { { sku: it, max: 60_000, strategy: "rows" } } } },
    "the same unit limit twice" => { limits: { units: [ { sku: "shirt", max: 1 }, { sku: "shirt", max: 2 } ] } }
  }.each do |description, attributes|
    it "refuses #{description}" do
      post_json("/v1/campaigns", campaign_body(**attributes))

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.media_type).to eq("application/problem+json")
      expect(answer).to include(code: "invalid_request", errors: [ include(:pointer, :detail) ] + answer[:errors].drop(1))
    end
  end

  it "explains a body that is not JSON" do
    post "/v1/campaigns", params: "{", headers: { "Authorization" => "Bearer #{store.last}", "Content-Type" => "application/json" }

    expect(response).to have_http_status(:bad_request)
  end

  it "publishes one version when two requests arrive at once", :committed do
    id = running_campaign
    2.times { post_json("/v1/campaigns/#{id}/versions", campaign_body[:version]) }

    [ 2, 3 ].map { |number| in_another_connection { Campaigns::Campaign.find(id).publish!(number) } }.each(&:value)

    expect(get_json("/v1/campaigns/#{id}")[:versions].count { it[:status] == "published" }).to eq(1)
  end

  it "refuses a coupon for a campaign without an offer for the cart" do
    id = running_campaign
    [ [ "coupons", { code: "WELCOME", single_use: true } ], [ "coupon_batches", { quantity: 1 } ] ].each do |path, body|
      expect(post_json("/v1/campaigns/#{id}/#{path}", body)[:code]).to eq("no_cart_offer")
    end
  end
end
