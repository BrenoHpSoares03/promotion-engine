class CreateRedemptions < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      -- Everything that can run out has the same shape, so one piece of code protects it all.
      CREATE TABLE limits (
        id           uuid PRIMARY KEY DEFAULT uuidv7(),
        campaign_id  uuid NOT NULL REFERENCES campaigns,
        kind         text NOT NULL CHECK (kind IN ('uses', 'uses_per_customer', 'budget', 'units')),
        customer_ref text,
        sku          text,
        max          bigint NOT NULL CHECK (max >= 0),
        reserved     bigint NOT NULL DEFAULT 0 CHECK (reserved >= 0),
        confirmed    bigint NOT NULL DEFAULT 0 CHECK (confirmed >= 0),
        CONSTRAINT limits_one_of_each UNIQUE NULLS NOT DISTINCT (campaign_id, kind, customer_ref, sku),
        CONSTRAINT limits_customer_matches_kind CHECK ((kind = 'uses_per_customer') = (customer_ref IS NOT NULL)),
        CONSTRAINT limits_sku_matches_kind CHECK ((kind = 'units') = (sku IS NOT NULL)),
        CONSTRAINT limits_not_exceeded CHECK (reserved + confirmed <= max)
      -- Free space in each page lets PostgreSQL update a busy counter without touching the indexes.
      ) WITH (fillfactor = 50);

      CREATE TABLE coupons (
        id          uuid PRIMARY KEY DEFAULT uuidv7(),
        store_id    uuid NOT NULL,
        campaign_id uuid NOT NULL,
        code        text NOT NULL CHECK (code ~ '^[A-Z0-9-]{4,40}$'),
        single_use  boolean NOT NULL,
        disabled_at timestamptz,
        UNIQUE (store_id, code),
        FOREIGN KEY (campaign_id, store_id) REFERENCES campaigns (id, store_id)
      );
      CREATE INDEX coupons_by_campaign ON coupons (campaign_id);

      CREATE TABLE redemptions (
        id              uuid PRIMARY KEY DEFAULT uuidv7(),
        store_id        uuid NOT NULL REFERENCES stores,
        idempotency_key text NOT NULL,
        request_hash    text NOT NULL,
        customer_ref    text NOT NULL,
        currency        text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
        cart            jsonb NOT NULL,
        -- Every discount applied and refused, with the reason, as the customer saw it.
        explanation     jsonb NOT NULL,
        subtotal        bigint NOT NULL CHECK (subtotal >= 0),
        discount        bigint NOT NULL CHECK (discount >= 0),
        total           bigint NOT NULL CHECK (total >= 0),
        status          text NOT NULL DEFAULT 'reserved'
                        CHECK (status IN ('reserved', 'confirmed', 'released', 'expired')),
        expires_at      timestamptz NOT NULL,
        settled_at      timestamptz,
        created_at      timestamptz NOT NULL DEFAULT now(),
        CONSTRAINT redemptions_same_request_once UNIQUE (store_id, idempotency_key),
        CONSTRAINT redemptions_add_up CHECK (total = subtotal - discount),
        CONSTRAINT redemptions_settled CHECK ((status = 'reserved') = (settled_at IS NULL))
      );
      CREATE INDEX redemptions_to_expire ON redemptions (expires_at) WHERE status = 'reserved';

      CREATE TABLE limit_usages (
        redemption_id uuid NOT NULL REFERENCES redemptions,
        limit_id      uuid NOT NULL REFERENCES limits,
        amount        bigint NOT NULL CHECK (amount > 0),
        PRIMARY KEY (redemption_id, limit_id)
      );
      CREATE INDEX limit_usages_by_limit ON limit_usages (limit_id);

      -- Only for single-use coupons. A shared code is protected by the limits of its campaign.
      CREATE TABLE coupon_claims (
        id            uuid PRIMARY KEY DEFAULT uuidv7(),
        coupon_id     uuid NOT NULL REFERENCES coupons,
        redemption_id uuid NOT NULL REFERENCES redemptions,
        released_at   timestamptz
      );
      CREATE UNIQUE INDEX coupon_claims_one_active ON coupon_claims (coupon_id) WHERE released_at IS NULL;
      CREATE INDEX coupon_claims_by_redemption ON coupon_claims (redemption_id);

      CREATE FUNCTION protect_redemption() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        IF to_jsonb(NEW) - '{status,settled_at}'::text[] <> to_jsonb(OLD) - '{status,settled_at}'::text[] THEN
          RAISE EXCEPTION 'redemption % can only change its status', OLD.id USING ERRCODE = 'restrict_violation';
        END IF;
        -- A payment can arrive after the reservation expired, and still be accepted if the limits allow it.
        IF (OLD.status, NEW.status) NOT IN (
          ('reserved', 'confirmed'), ('reserved', 'released'), ('reserved', 'expired'), ('expired', 'confirmed')
        ) THEN
          RAISE EXCEPTION 'redemption % cannot go from % to %', OLD.id, OLD.status, NEW.status
            USING ERRCODE = 'restrict_violation';
        END IF;
        RETURN NEW;
      END $$;
      CREATE TRIGGER redemptions_protected BEFORE UPDATE ON redemptions
        FOR EACH ROW EXECUTE FUNCTION protect_redemption();

      CREATE FUNCTION reject_history_change() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        RAISE EXCEPTION '% keeps its history', TG_TABLE_NAME USING ERRCODE = 'restrict_violation';
      END $$;
      CREATE TRIGGER redemptions_kept BEFORE DELETE OR TRUNCATE ON redemptions
        FOR EACH STATEMENT EXECUTE FUNCTION reject_history_change();
      CREATE TRIGGER limit_usages_kept BEFORE UPDATE OR DELETE OR TRUNCATE ON limit_usages
        FOR EACH STATEMENT EXECUTE FUNCTION reject_history_change();
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
