require "rails_helper"

# With few rows PostgreSQL prefers to read the whole table, so that is turned off here. What matters is that an index
# fits each query. docs/load-test.md has the plans with a million rows.
RSpec.describe "The main queries use an index" do
  def queries
    sql = []
    subscriber = ->(event) { sql << event.payload.values_at(:sql, :type_casted_binds) unless event.payload[:name] == "SCHEMA" }
    ActiveSupport::Notifications.subscribed(subscriber, "sql.active_record") { yield }
    sql
  end

  def plan_of(table, &)
    run("SET LOCAL enable_seqscan = off")
    query, binds = queries(&).find { |sql, _| sql.start_with?("SELECT") && sql.include?(table) }
    literals = Array(binds).map { connection.quote(it) }
    run("EXPLAIN #{query.gsub(/\$(\d+)/) { literals[$1.to_i - 1] }}").map { it["QUERY PLAN"] }.join("\n")
  end

  it "to find expired reservations" do
    expect(plan_of("redemptions") { Redemptions::Expire.batch }).to include("redemptions_to_expire")
  end

  it "to find the offers of a cart" do
    store_id = create_store
    version_id = create_version(campaign_id: create_campaign(store_id:))
    run(<<~SQL)
      INSERT INTO offers (campaign_version_id, kind, sku, percent_bps)
      SELECT '#{version_id}', 'percent', 'product-' || number, 1000 FROM generate_series(1, 2000) AS number;
      ANALYZE offers, campaign_versions, campaigns;
    SQL
    cart = Pricing::Cart.new([ Pricing::Cart::Line.new(sku: "shirt", category: "clothes", unit_price: 1, quantity: 1) ])
    plan = plan_of("offers") { Campaigns::Running.for_cart(store_id, "USD", cart) }

    expect(plan).to include("offers_by_sku", "offers_by_category")
  end

  it "to find waiting events" do
    expect(plan_of("outbox_events") { Events::Outbox.publish_batch }).to include("outbox_events_waiting")
  end

  it "to find a repeated request" do
    plan = plan_of("redemptions") { Redemptions::Redemption.find_by(store_id: create_store, idempotency_key: "a") }
    expect(plan).to include("redemptions_same_request_once")
  end
end
