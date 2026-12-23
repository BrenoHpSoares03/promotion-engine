-- The plans of the main queries, after load:seed and load:history:
-- docker compose exec -T postgres psql -U promotion -d promotion_engine < load/plans.sql
\pset format unaligned
\pset tuples_only on
\pset footer off
SET plan_cache_mode = force_custom_plan;

\echo '# Reservations that expired'
EXPLAIN (ANALYZE, COSTS OFF, TIMING OFF, BUFFERS OFF)
SELECT id FROM redemptions WHERE status = 'reserved' AND expires_at <= now()
ORDER BY expires_at LIMIT 200 FOR UPDATE SKIP LOCKED;

\echo '# A request that was repeated'
EXPLAIN (ANALYZE, COSTS OFF, TIMING OFF, BUFFERS OFF)
SELECT * FROM redemptions WHERE store_id = (SELECT max(id::text)::uuid FROM stores) AND idempotency_key = 'old-77777';

\echo '# The offers of a cart'
EXPLAIN (ANALYZE, COSTS OFF, TIMING OFF, BUFFERS OFF)
SELECT offers.id FROM offers
JOIN campaign_versions ON campaign_versions.id = offers.campaign_version_id
JOIN campaigns ON campaigns.id = campaign_versions.campaign_id
WHERE campaigns.store_id = (SELECT max(id::text)::uuid FROM stores) AND campaign_versions.status = 'published'
  AND campaign_versions.ends_at > now() AND (offers.sku IN ('product-1', 'product-2') OR offers.category IN ('clothes'));

\echo '# Events that wait for Kafka'
EXPLAIN (ANALYZE, COSTS OFF, TIMING OFF, BUFFERS OFF)
SELECT * FROM outbox_events WHERE published_at IS NULL ORDER BY id LIMIT 500 FOR UPDATE SKIP LOCKED;
