module ApiHelpers
  def store = @store ||= Campaigns::Store.create_with_key!("Shop")

  def post_json(path, body = {}, key: store.last, headers: {})
    post path, params: body.to_json,
               headers: { "Authorization" => "Bearer #{key}", "Content-Type" => "application/json", **headers }
    answer
  end

  def get_json(path, key: store.last)
    # Outside the tests, each request starts with an empty one.
    ActiveRecord::Base.connection_pool.clear_query_cache
    get path, headers: { "Authorization" => "Bearer #{key}" }
    answer
  end

  def answer = response.parsed_body.deep_symbolize_keys

  def campaign_body(offers: [ { kind: "percent", sku: "shirt", percent_bps: 2000 } ], starts_at: 1.day.ago,
                    ends_at: 1.day.from_now, **attributes)
    { name: "Black Friday", currency: "USD", version: { starts_at:, ends_at:, offers: }, **attributes }
  end

  def running_campaign(**)
    id = post_json("/v1/campaigns", campaign_body(**)).fetch(:id)
    post_json("/v1/campaigns/#{id}/publish", { version: 1 })
    id
  end

  # A campaign whose coupon takes 10% off the cart.
  def running_coupon(code: "WELCOME", single_use: false, **offer)
    id = running_campaign(name: "Welcome", offers: [ { kind: "percent", percent_bps: 1000, **offer } ])
    post_json("/v1/campaigns/#{id}/coupons", { code:, single_use: })
    id
  end

  def cart(*lines, **attributes)
    lines = [ { sku: "shirt", unit_price: 5000, quantity: 2 } ] if lines.empty?
    { currency: "USD", lines:, **attributes }
  end

  def reserve(cart, total:, key: SecureRandom.uuid, customer: "c1")
    post_json("/v1/redemptions", cart.merge(customer_ref: customer, total:), headers: { "Idempotency-Key" => key })
  end

  def limits_of(campaign_id)
    get_json("/v1/campaigns/#{campaign_id}")[:limits].to_h { [ it[:kind].to_sym, it.values_at(:reserved, :confirmed) ] }
  end

  # What PostgreSQL being down looks like to the application.
  def database_down
    allow(ActiveRecord::Base.connection_pool).to receive(:with_connection)
      .and_raise(ActiveRecord::ConnectionNotEstablished, "connection refused")
  end
end
