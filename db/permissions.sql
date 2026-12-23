-- What each process may do. Migrations run as the owner of the tables, and no process does.
-- The whole list is applied again after each migration, because PostgreSQL's schema dump leaves permissions out.
DO $$
DECLARE
  name text;
BEGIN
  FOREACH name IN ARRAY ARRAY['promotion_api', 'promotion_worker', 'promotion_publisher', 'promotion_reporter',
                            'promotion_monitor'] LOOP
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = name) THEN
      EXECUTE format('CREATE ROLE %I NOLOGIN', name);
    END IF;
    EXECUTE format('REVOKE ALL ON ALL TABLES IN SCHEMA public FROM %I', name);
    EXECUTE format('GRANT USAGE ON SCHEMA public TO %I', name);
  END LOOP;
END $$;

-- The API and the screen.
GRANT SELECT ON stores, campaign_stats TO promotion_api;
GRANT SELECT, INSERT, UPDATE (name, max_uses_per_customer) ON campaigns TO promotion_api;
-- Triggers refuse changes to versions that were already published.
GRANT SELECT, INSERT, UPDATE, DELETE ON campaign_versions, offers TO promotion_api;
GRANT SELECT, INSERT, UPDATE (max, reserved, confirmed) ON limits TO promotion_api;
GRANT SELECT, INSERT, UPDATE (updated_at) ON coupon_batches TO promotion_api;
GRANT SELECT, INSERT, UPDATE (disabled_at) ON coupons TO promotion_api;
GRANT SELECT, INSERT, UPDATE (status, settled_at) ON redemptions TO promotion_api;
GRANT SELECT, INSERT, UPDATE (state, redemption_id) ON limit_units TO promotion_api;
GRANT SELECT, INSERT ON limit_usages TO promotion_api;
GRANT SELECT, INSERT, UPDATE (released_at) ON coupon_claims TO promotion_api;
GRANT SELECT (id), INSERT ON outbox_events TO promotion_api;

-- Maintenance and Sidekiq.
GRANT SELECT, UPDATE (status, settled_at) ON redemptions TO promotion_worker;
GRANT SELECT, UPDATE (reserved, confirmed) ON limits TO promotion_worker;
GRANT SELECT, UPDATE (state, redemption_id) ON limit_units TO promotion_worker;
GRANT SELECT ON limit_usages TO promotion_worker;
GRANT SELECT, UPDATE (released_at) ON coupon_claims TO promotion_worker;
GRANT SELECT, UPDATE (created, updated_at) ON coupon_batches TO promotion_worker;
GRANT INSERT ON coupons TO promotion_worker;
GRANT SELECT, INSERT, DELETE ON outbox_events TO promotion_worker;
GRANT SELECT, DELETE ON consumed_events TO promotion_worker;

GRANT SELECT, UPDATE (published_at) ON outbox_events TO promotion_publisher;

GRANT SELECT, INSERT ON consumed_events TO promotion_reporter;
GRANT SELECT, INSERT, UPDATE ON campaign_stats TO promotion_reporter;

GRANT SELECT ON limits, limit_units, limit_usages, redemptions, campaigns, campaign_versions, outbox_events, consumed_events
  TO promotion_monitor;
