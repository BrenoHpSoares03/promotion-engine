# Looks at the tables of every module from outside, with a database user that can only read. So a mistake in the code of a
# module does not hide itself.
module Monitoring
  # Apart from the numbers of the API, which would show these as zero because it never checks them.
  REGISTRY = Prometheus::Client::Registry.new

  # Each check is one statement, which sees one moment of the database. A reservation in progress cannot confuse it.
  CHECKS = {
    promotion_wrong_limits: [ "Limits whose count is not the sum of their reservations", <<~SQL ],
      SELECT (
        SELECT count(*) FROM (
          SELECT limits.id FROM limits
          LEFT JOIN limit_usages ON limit_usages.limit_id = limits.id
          LEFT JOIN redemptions ON redemptions.id = limit_usages.redemption_id
          WHERE strategy = 'counter'
          GROUP BY limits.id
          HAVING reserved <> coalesce(sum(amount) FILTER (WHERE redemptions.status = 'reserved'), 0)
              OR confirmed <> coalesce(sum(amount) FILTER (WHERE redemptions.status = 'confirmed'), 0)
        ) AS counters
      ) + (
        SELECT count(DISTINCT limit_id) FROM limit_units LEFT JOIN redemptions ON redemptions.id = redemption_id
        WHERE state <> coalesce(redemptions.status, 'free')
      ) AS value
    SQL
    promotion_oldest_waiting_event_seconds: [ "Age of the oldest event that did not reach Kafka", <<~SQL ],
      SELECT coalesce(extract(epoch FROM now() - min(occurred_at)), 0) AS value
      FROM outbox_events WHERE published_at IS NULL
    SQL
    promotion_oldest_uncounted_event_seconds: [ "Age of the oldest event sent to Kafka and missing in the reports", <<~SQL ],
      SELECT coalesce(extract(epoch FROM now() - min(published_at)), 0) AS value FROM outbox_events
      WHERE published_at > now() - interval '1 hour'
        AND NOT EXISTS (SELECT FROM consumed_events WHERE consumed_events.id = outbox_events.id)
    SQL
    promotion_oldest_overdue_reservation_seconds: [ "How long ago the oldest unpaid reservation should have expired", <<~SQL ],
      SELECT coalesce(extract(epoch FROM now() - min(expires_at)), 0) AS value
      FROM redemptions WHERE status = 'reserved' AND expires_at <= now()
    SQL
    promotion_reservations: [ "Reservations that wait for a payment", <<~SQL ],
      SELECT count(*) AS value FROM redemptions WHERE status = 'reserved'
    SQL
    # The first 100 of each kind, so that many products that sold out do not hide a budget.
    promotion_limit_used_ratio: [ "How much of each limit of the running campaigns was used", <<~SQL, %i[campaign kind sku] ]
      SELECT * FROM (
        SELECT used.*, row_number() OVER (PARTITION BY kind ORDER BY value DESC) AS place FROM (
          SELECT campaigns.name AS campaign, limits.kind, coalesce(limits.sku, '') AS sku,
                 max(CASE strategy WHEN 'counter' THEN (reserved + confirmed)::float
                     ELSE (SELECT count(*) FROM limit_units WHERE limit_id = limits.id AND state <> 'free') END / greatest(max, 1)) AS value
          FROM limits JOIN campaigns ON campaigns.id = limits.campaign_id
          JOIN campaign_versions ON campaign_versions.campaign_id = campaigns.id
          WHERE campaign_versions.status = 'published' AND now() BETWEEN starts_at AND ends_at AND customer_ref IS NULL
          GROUP BY 1, 2, 3
        ) AS used
      ) AS ranked WHERE place <= 100
    SQL
  }.freeze

  GAUGES = CHECKS.to_h { |name, (docstring, _, labels)| [ name, REGISTRY.gauge(name, docstring:, labels: labels || []) ] }.freeze
  CHECKED_AT = REGISTRY.gauge(:promotion_checked_timestamp_seconds, docstring: "When the last complete check ended")

  def self.check
    CHECKS.each do |name, (_, sql, labels)|
      rows = ActiveRecord::Base.connection.exec_query(sql)
      gauge = GAUGES.fetch(name)
      # A campaign that ended must not keep its last number.
      gauge.values.each_key { gauge.set(0, labels: it) } if labels
      rows.each { gauge.set(it["value"].to_f, labels: it.symbolize_keys.slice(*labels)) }
    end
    CHECKED_AT.set(Time.current.to_f)
  end
end
