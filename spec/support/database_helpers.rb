# Writes SQL directly, as a script or a manual fix would. The database has to protect itself from those too.
module DatabaseHelpers
  def connection = ActiveRecord::Base.connection

  def run(sql, connection: self.connection) = connection.execute(sql).to_a

  def insert(table, connection: self.connection, **values)
    columns = values.keys.map { connection.quote_column_name(it) }.join(", ")
    literals = values.values.map { connection.quote(it.is_a?(Hash) ? it.to_json : it) }.join(", ")
    run("INSERT INTO #{table} (#{columns}) VALUES (#{literals}) RETURNING id", connection:).first["id"]
  end

  # In a savepoint, so that the test can go on after the database refuses.
  def attempt(&) = connection.transaction(requires_new: true, &)

  def refuse_with(constraint_or_message)
    raise_error(ActiveRecord::StatementInvalid, /#{Regexp.escape(constraint_or_message)}/)
  end

  def create_store = insert(:stores, name: "Shop", api_key_digest: SecureRandom.hex)

  def create_campaign(store_id: create_store, **values)
    insert(:campaigns, store_id:, name: "Black Friday", currency: "BRL", **values)
  end

  def create_version(campaign_id: create_campaign, number: 1, **values)
    insert(:campaign_versions, campaign_id:, number:, starts_at: "2026-11-27", ends_at: "2026-11-28", **values)
  end

  def create_offer(campaign_version_id: create_version, **values)
    values = { kind: "percent", percent_bps: 2000, sku: "SHIRT" } if values.empty?
    insert(:offers, campaign_version_id:, **values)
  end

  def create_limit(campaign_id: create_campaign, kind: "uses", max: 10, **values)
    insert(:limits, campaign_id:, kind:, max:, **values)
  end

  def create_coupon(store_id: create_store, campaign_id: create_campaign(store_id:), code: "WELCOME-10", single_use: true)
    insert(:coupons, store_id:, campaign_id:, code:, single_use:)
  end

  def create_redemption(store_id: create_store, idempotency_key: SecureRandom.uuid, **values)
    insert(:redemptions, store_id:, idempotency_key:, request_hash: "hash", customer_ref: "customer-1",
           currency: "BRL", cart: { items: [] }, explanation: { applied: [] }, uses: "[]",
           subtotal: 30_000, discount: 9_300, total: 20_700, expires_at: 10.minutes.from_now, **values)
  end

  def publish(version_id) = run("UPDATE campaign_versions SET status = 'published' WHERE id = '#{version_id}'")
end
