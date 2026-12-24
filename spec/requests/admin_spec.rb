require "rails_helper"

RSpec.describe "Screen", type: :request do
  around do |example|
    ENV.update("ADMIN_USER" => "ana", "ADMIN_PASSWORD" => "secret")
    example.run
  ensure
    ENV.delete("ADMIN_USER")
    ENV.delete("ADMIN_PASSWORD")
  end

  let(:login) { { "Authorization" => ActionController::HttpAuthentication::Basic.encode_credentials("ana", "secret") } }
  def text = Nokogiri::HTML(response.body).css("main").text.squish

  def visit(path, **params) = get(path, params:, headers: login)

  def submit(**attributes)
    values = { store_id: store.first.id, name: "Spring", currency: "USD", starts_at: "2026-01-01T00:00", ends_at: "2030-01-01T00:00",
               kind: "percent", percent: "12.5", sku: "shirt", **attributes }
    post "/admin/campaigns", params: { campaign: values }, headers: login
  end

  it "asks for the password" do
    get "/admin/campaigns"
    expect(response).to have_http_status(:unauthorized)

    get "/admin/campaigns", headers: { "Authorization" => ActionController::HttpAuthentication::Basic.encode_credentials("ana", "x") }
    expect(response).to have_http_status(:unauthorized)
  end

  it "stays closed without a password in the environment" do
    ENV.delete("ADMIN_PASSWORD")
    visit "/admin/campaigns"

    expect(response).to have_http_status(:forbidden)
  end

  it "creates, publishes and ends a campaign" do
    submit(units: "10", budget: "100.50", max_uses_per_customer: "2")
    follow_redirect!(headers: login)
    expect(text).to include("Draft created", "12.5% off shirt", "10 left of 10", "USD 100.50 left", "Each customer can use it 2 times")

    campaign = Campaigns::Campaign.last
    2.times { post "/admin/campaigns/#{campaign.id}/publish", params: { version: 1 }, headers: login }
    follow_redirect!(headers: login)
    expect(text).to include("Someone already published", "Running")

    post "/admin/campaigns/#{campaign.id}/retire", headers: login
    follow_redirect!(headers: login)
    expect(text).to include("Ended")
  end

  {
    { kind: "amount_off", amount_off: "1.50", category: "clothes", sku: "" } => "USD 1.50 off everything in clothes",
    { kind: "buy_x_pay_y", buy_quantity: "3", pay_quantity: "2" } => "Buy 3 of shirt, pay for 2",
    { kind: "flash_price", price: "150" } => "shirt at USD 150.00",
    { sku: "", coupon: "welcome", min_subtotal: "20" } => "12.5% off the cart, with a coupon from USD 20.00"
  }.each do |attributes, expected|
    it "creates the offer: #{expected}" do
      submit(**attributes)
      follow_redirect!(headers: login)

      expect(text).to include(expected)
    end
  end

  {
    { percent: "abc" } => "percent_bps",
    { percent: "1.234" } => "percent_bps",
    { sku: "" } => "Coupon is needed",
    { sku: "", coupon: "a b" } => "Coupon",
    { coupon: "welcome" } => "only for an offer for the whole cart",
    { store_id: SecureRandom.uuid } => "has to be chosen",
    { ends_at: "2020-01-01T00:00" } => "ends_at must be after starts_at",
    { kind: "other" } => "kind",
    { units: "-1" } => "max"
  }.each do |attributes, expected|
    it "explains what is wrong with #{attributes}" do
      submit(**attributes)

      expect(response).to have_http_status(:unprocessable_content)
      expect(text).to include(expected)
      expect(Campaigns::Campaign.count).to eq(0)
    end
  end

  it "does not create the campaign when its coupon exists" do
    running_coupon(code: "WELCOME")

    expect { submit(coupon: "WELCOME", sku: "") }.not_to change(Campaigns::Campaign, :count)
    expect(text).to include("already has a coupon")
  end

  it "shows the reservations as they happen" do
    id = running_campaign(limits: { units: [ { sku: "shirt", max: 10 } ] })
    reserve(cart, total: 8000)
    Reporting::CampaignStats.count(Events::Outbox.all.map { Reporting::Event.parse(it.to_message[:payload]) })
    visit "/admin/campaigns/#{id}/live"

    page = Nokogiri::HTML(response.body)
    expect(page.at_css("turbo-frame#live").text.squish).to include("8 left of 10", "2 on hold", "1 in total")
    expect(page.css(".hour title").last.text).to eq("1 reservation, this minute")
  end

  it "lists the campaigns" do
    visit "/admin/campaigns"
    expect(text).to include("There are no campaigns yet")

    running_campaign(name: "Now", limits: { uses: 5 })
    running_campaign(name: "Later", starts_at: 1.hour.from_now)
    running_campaign(name: "Past", starts_at: 2.days.ago, ends_at: 1.day.ago)
    visit "/admin/campaigns"
    expect(text).to include("Now Shop Running 0 of 5 No limit", "Later Shop Scheduled", "Past Shop Ended")
  end

  it "explains the price of a cart" do
    running_campaign(name: "Shirts")
    running_campaign(name: "Smaller", offers: [ { kind: "percent", sku: "shirt", percent_bps: 100 } ])
    running_coupon(min_subtotal: 50_000)
    lines = { "0" => { sku: "shirt", price: "50", quantity: "2" }, "1" => { sku: "" } }
    visit "/admin/simulation", simulation: { store_id: store.first.id, currency: "USD", coupon: "WELCOME", lines: }

    expect(text).to include("2 × shirt USD 100.00", "Shirts -USD 20.00", "Smaller was not used: another offer takes more off",
                            "WELCOME was not used: the cart is below its minimum", "Total USD 80.00")

    visit "/admin/simulation", simulation: { store_id: store.first.id, currency: "USD", lines: { "0" => { sku: "shirt", price: "x", quantity: "2" } } }
    expect(text).to include("/lines/0/unit_price")
  end

  it "says so when the campaign does not exist or the database is down" do
    visit "/admin/campaigns/#{SecureRandom.uuid}"
    expect(response).to have_http_status(:not_found)

    database_down
    visit "/admin/campaigns"
    expect(response).to have_http_status(:service_unavailable)
  end
end
