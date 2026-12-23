-- What the application may do. Migrations run as the owner of the tables, and the application never does.
-- The whole list is applied again after each migration, because PostgreSQL's schema dump leaves permissions out.
DO $$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'promotion_app') THEN
    CREATE ROLE promotion_app NOLOGIN;
  END IF;
END $$;

REVOKE ALL ON ALL TABLES IN SCHEMA public FROM promotion_app;
GRANT USAGE ON SCHEMA public TO promotion_app;

GRANT SELECT ON stores TO promotion_app;
GRANT SELECT, INSERT, UPDATE (name, max_uses_per_customer) ON campaigns TO promotion_app;
-- Triggers refuse changes to versions that were already published.
GRANT SELECT, INSERT, UPDATE, DELETE ON campaign_versions, offers TO promotion_app;
GRANT SELECT, INSERT, UPDATE (max, reserved, confirmed) ON limits TO promotion_app;
GRANT SELECT, INSERT, UPDATE (created, updated_at) ON coupon_batches TO promotion_app;
GRANT SELECT, INSERT, UPDATE (disabled_at) ON coupons TO promotion_app;
GRANT SELECT, INSERT, UPDATE (status, settled_at) ON redemptions TO promotion_app;
GRANT SELECT, INSERT ON limit_usages TO promotion_app;
GRANT SELECT, INSERT, UPDATE (published_at), DELETE ON outbox_events TO promotion_app;
GRANT SELECT, INSERT, DELETE ON consumed_events TO promotion_app;
GRANT SELECT, INSERT, UPDATE ON campaign_stats TO promotion_app;
GRANT SELECT, INSERT, UPDATE (released_at) ON coupon_claims TO promotion_app;
