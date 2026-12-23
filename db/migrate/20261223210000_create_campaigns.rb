class CreateCampaigns < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      CREATE TABLE stores (
        id             uuid PRIMARY KEY DEFAULT uuidv7(),
        name           text NOT NULL,
        api_key_digest text NOT NULL UNIQUE,
        created_at     timestamptz NOT NULL DEFAULT now()
      );

      CREATE TABLE campaigns (
        id                    uuid PRIMARY KEY DEFAULT uuidv7(),
        store_id              uuid NOT NULL REFERENCES stores,
        name                  text NOT NULL,
        currency              text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
        max_uses_per_customer bigint CHECK (max_uses_per_customer > 0),
        created_at            timestamptz NOT NULL DEFAULT now(),
        -- Lets a coupon prove that it belongs to the same store as its campaign.
        UNIQUE (id, store_id)
      );
      CREATE INDEX campaigns_by_store ON campaigns (store_id);

      -- A change to a published campaign is a new version, so that an old price can always be explained.
      CREATE TABLE campaign_versions (
        id          uuid PRIMARY KEY DEFAULT uuidv7(),
        campaign_id uuid NOT NULL REFERENCES campaigns,
        number      integer NOT NULL CHECK (number > 0),
        status      text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'published', 'retired')),
        starts_at   timestamptz NOT NULL,
        ends_at     timestamptz NOT NULL,
        created_at  timestamptz NOT NULL DEFAULT now(),
        UNIQUE (campaign_id, number),
        CONSTRAINT campaign_versions_period CHECK (ends_at > starts_at)
      );
      CREATE UNIQUE INDEX campaign_versions_one_published ON campaign_versions (campaign_id) WHERE status = 'published';
      CREATE INDEX campaign_versions_running ON campaign_versions (ends_at) WHERE status = 'published';

      CREATE TABLE offers (
        id                  uuid PRIMARY KEY DEFAULT uuidv7(),
        campaign_version_id uuid NOT NULL REFERENCES campaign_versions ON DELETE CASCADE,
        kind                text NOT NULL CHECK (kind IN ('percent', 'amount_off', 'buy_x_pay_y', 'flash_price')),
        -- One product, one category or, without either, the whole cart.
        sku                 text,
        category            text,
        min_subtotal        bigint NOT NULL DEFAULT 0 CHECK (min_subtotal >= 0),
        -- Hundredths of a percent: 1250 is 12.5%.
        percent_bps         integer CHECK (percent_bps BETWEEN 1 AND 10000),
        amount_off          bigint CHECK (amount_off > 0),
        buy_quantity        integer,
        pay_quantity        integer CHECK (pay_quantity > 0),
        price               bigint CHECK (price >= 0),
        CONSTRAINT offers_values_match_kind CHECK (
          (kind = 'percent') = (percent_bps IS NOT NULL)
          AND (kind = 'amount_off') = (amount_off IS NOT NULL)
          AND (kind = 'buy_x_pay_y') = (buy_quantity IS NOT NULL)
          AND (kind = 'buy_x_pay_y') = (pay_quantity IS NOT NULL)
          AND (kind = 'flash_price') = (price IS NOT NULL)
        ),
        CONSTRAINT offers_pay_less_than_bought CHECK (buy_quantity > pay_quantity),
        CONSTRAINT offers_one_target CHECK (num_nonnulls(sku, category) <= 1),
        CONSTRAINT offers_by_unit_need_a_product CHECK (kind NOT IN ('buy_x_pay_y', 'flash_price') OR sku IS NOT NULL),
        CONSTRAINT offers_minimum_is_for_carts CHECK (min_subtotal = 0 OR num_nonnulls(sku, category) = 0)
      );
      CREATE INDEX offers_by_version ON offers (campaign_version_id);

      CREATE FUNCTION protect_published_version() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        IF OLD.status = 'draft' THEN
          RETURN CASE TG_OP WHEN 'DELETE' THEN OLD ELSE NEW END;
        END IF;
        IF TG_OP = 'UPDATE' AND OLD.status = 'published' AND NEW.status = 'retired'
           AND to_jsonb(NEW) - 'status' = to_jsonb(OLD) - 'status' THEN
          RETURN NEW;
        END IF;
        RAISE EXCEPTION 'campaign version % was published and can only be retired', OLD.id
          USING ERRCODE = 'restrict_violation';
      END $$;
      CREATE TRIGGER campaign_versions_protected BEFORE UPDATE OR DELETE ON campaign_versions
        FOR EACH ROW EXECUTE FUNCTION protect_published_version();

      CREATE FUNCTION protect_published_offers() RETURNS trigger LANGUAGE plpgsql AS $$
      DECLARE
        version_id uuid;
        version_status text;
      BEGIN
        FOREACH version_id IN ARRAY CASE TG_OP
          WHEN 'INSERT' THEN ARRAY[NEW.campaign_version_id]
          WHEN 'DELETE' THEN ARRAY[OLD.campaign_version_id]
          ELSE ARRAY[OLD.campaign_version_id, NEW.campaign_version_id]
        END LOOP
          -- The lock makes a publication wait for this change, and this change wait for a publication.
          SELECT status INTO version_status FROM campaign_versions WHERE id = version_id FOR SHARE;
          IF version_status <> 'draft' THEN
            RAISE EXCEPTION 'offers of campaign version % were published', version_id
              USING ERRCODE = 'restrict_violation';
          END IF;
        END LOOP;
        RETURN CASE TG_OP WHEN 'DELETE' THEN OLD ELSE NEW END;
      END $$;
      CREATE TRIGGER offers_protected BEFORE INSERT OR UPDATE OR DELETE ON offers
        FOR EACH ROW EXECUTE FUNCTION protect_published_offers();
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
