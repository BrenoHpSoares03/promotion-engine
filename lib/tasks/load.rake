# Data for the load tests in load/. Never for production.
namespace :load do
  desc "Create a store with 1,000 running campaigns and the flash sales, and show what k6 needs as JSON"
  task seed: :environment do
    store, api_key = Campaigns::Store.create_with_key!("Load test")
    period = { starts_at: 1.hour.ago, ends_at: 1.day.from_now }
    publish = lambda do |name, sku, offer, limits|
      campaign = Campaigns::Campaign.draft!(store_id: store.id, name:, currency: "USD", limits:, version: { **period, offers: [ offer ] })
      campaign.publish!(1)
      { sku:, campaign_id: campaign.id }
    end

    1000.times do |index|
      offer = { kind: "percent", percent_bps: 500 + index, sku: "product-#{index}" }
      publish.call("Campaign #{index}", offer[:sku], offer, {})
    end
    # Enough units to never run out, and few enough to run out at once.
    sales = %w[counter rows].product([ 100_000, 1_000 ]).to_h do |strategy, max|
      sku = "flash-#{strategy}-#{max}"
      offer = { kind: "flash_price", price: 15_000, sku: }
      [ "#{strategy}_#{max}", publish.call(sku, sku, offer, { units: [ { sku:, max:, strategy: } ] }) ]
    end
    puts({ key: api_key, sales: }.to_json)
  end

  desc "Add a million old redemptions, to see the query plans of a busy store"
  task history: :environment do
    connection = ActiveRecord::Base.connection
    connection.execute("SET statement_timeout = 0")
    connection.execute(<<~SQL)
      INSERT INTO redemptions (store_id, idempotency_key, request_hash, customer_ref, currency, cart, explanation, uses,
                               subtotal, discount, total, status, expires_at, settled_at)
      SELECT (SELECT id FROM stores ORDER BY id DESC LIMIT 1), 'old-' || number, '', 'customer-' || number % 50000, 'USD',
             '[]', '{}', '[]', 1000, 0, 1000, 'confirmed', now() - interval '1 day', now() - interval '1 day'
      FROM generate_series(1, 1000000) AS number
    SQL
    connection.execute("VACUUM ANALYZE")
  end
end
