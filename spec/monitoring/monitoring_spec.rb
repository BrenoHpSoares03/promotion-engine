require "rails_helper"

RSpec.describe Monitoring, type: :request do
  def value(name, **labels) = described_class::GAUGES.fetch(name).get(labels:)

  it "accepts the counts that the reservations made" do
    running_campaign(limits: { budget: 10_000, units: [ { sku: "shirt", max: 4, strategy: "rows" } ] })
    ids = Array.new(2) { reserve(cart, total: 8000)[:id] }
    post_json("/v1/redemptions/#{ids.first}/confirm")
    described_class.check

    expect(value(:promotion_wrong_limits)).to eq(0)
    expect(value(:promotion_reservations)).to eq(1)
    expect(value(:promotion_limit_used_ratio, campaign: "Black Friday", kind: "units", sku: "shirt")).to eq(1)
    expect(value(:promotion_limit_used_ratio, campaign: "Black Friday", kind: "budget", sku: "")).to eq(0.4)
  end

  it "finds a counter and a row that someone changed by hand" do
    running_campaign(limits: { uses: 10, units: [ { sku: "shirt", max: 4, strategy: "rows" } ] })
    reserve(cart, total: 8000)
    run("UPDATE limits SET reserved = reserved + 1 WHERE kind = 'uses'")
    run("UPDATE limit_units SET state = 'confirmed' WHERE state = 'reserved'")
    described_class.check

    expect(value(:promotion_wrong_limits)).to eq(2)
  end

  it "measures what is late" do
    running_campaign
    reserve(cart, total: 8000)
    # The clock of PostgreSQL does not travel with the tests.
    run("UPDATE outbox_events SET occurred_at = now() - interval '40 seconds'")
    create_redemption(expires_at: 50.seconds.ago)
    described_class.check
    expect(value(:promotion_oldest_waiting_event_seconds)).to be_within(5).of(40)
    expect(value(:promotion_oldest_overdue_reservation_seconds)).to be_within(5).of(50)

    run("UPDATE outbox_events SET published_at = now() - interval '70 seconds'")
    described_class.check
    expect(value(:promotion_oldest_waiting_event_seconds)).to eq(0)
    expect(value(:promotion_oldest_uncounted_event_seconds)).to be_within(5).of(70)
  end

  it "shows the numbers on a port of its own, and nothing else" do
    server = Metrics.serve
    post_json("/v1/quotes", {})
    metrics = Net::HTTP.get(URI("http://127.0.0.1:#{Metrics::PORT}/metrics"))

    expect(metrics).to include('api_problems_total{code="invalid_request"}', 'route="v1/quotes#create",status="422"')
    # A zero here would hide a wrong limit, or look like a check from 1970.
    expect(metrics).not_to include("promotion_")
    expect(Net::HTTP.get_response(URI("http://127.0.0.1:#{Metrics::PORT}/v1/quotes")).code).to eq("404")
  ensure
    server&.stop(true)
  end

  it "adds the numbers of several processes together" do
    Dir.mktmpdir do |dir|
      store = Prometheus::Client::DataStores::DirectFileStore.new(dir:)
      totals = store.for_metric(:requests, metric_type: :counter)
      totals.increment(labels: { route: "quotes" }, by: 2)
      child = fork do
        totals.increment(labels: { route: "quotes" })
        exit!(0)
      end
      Process.wait(child)

      expect(totals.all_values).to eq({ route: "quotes" } => 3)
    end
  end

  it "shows a budget even when many products sold out" do
    campaign_id = running_campaign(name: "Budget", limits: { budget: 100 })
    run("UPDATE limits SET confirmed = 95 WHERE campaign_id = '#{campaign_id}'")
    products = Array.new(110) { { sku: "product-#{it}", max: 1 } }
    products.each_slice(100) { |units| run("UPDATE limits SET confirmed = 1 WHERE campaign_id = '#{running_campaign(limits: { units: })}'") }
    described_class.check

    expect(value(:promotion_limit_used_ratio, campaign: "Budget", kind: "budget", sku: "")).to eq(0.95)
  end
end
