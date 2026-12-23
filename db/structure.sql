SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: protect_published_offers(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.protect_published_offers() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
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


--
-- Name: protect_published_version(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.protect_published_version() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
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


--
-- Name: protect_redemption(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.protect_redemption() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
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


--
-- Name: reject_history_change(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.reject_history_change() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  RAISE EXCEPTION '% keeps its history', TG_TABLE_NAME USING ERRCODE = 'restrict_violation';
END $$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: ar_internal_metadata; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ar_internal_metadata (
    key character varying NOT NULL,
    value character varying,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: campaign_stats; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.campaign_stats (
    campaign_id uuid NOT NULL,
    minute timestamp with time zone NOT NULL,
    reserved bigint DEFAULT 0 NOT NULL,
    confirmed bigint DEFAULT 0 NOT NULL,
    released bigint DEFAULT 0 NOT NULL,
    expired bigint DEFAULT 0 NOT NULL,
    discount bigint DEFAULT 0 NOT NULL
);


--
-- Name: campaign_versions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.campaign_versions (
    id uuid DEFAULT uuidv7() NOT NULL,
    campaign_id uuid NOT NULL,
    number integer NOT NULL,
    status text DEFAULT 'draft'::text NOT NULL,
    starts_at timestamp with time zone NOT NULL,
    ends_at timestamp with time zone NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT campaign_versions_number_check CHECK ((number > 0)),
    CONSTRAINT campaign_versions_period CHECK ((ends_at > starts_at)),
    CONSTRAINT campaign_versions_status_check CHECK ((status = ANY (ARRAY['draft'::text, 'published'::text, 'retired'::text])))
);


--
-- Name: campaigns; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.campaigns (
    id uuid DEFAULT uuidv7() NOT NULL,
    store_id uuid NOT NULL,
    name text NOT NULL,
    currency text NOT NULL,
    max_uses_per_customer bigint,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT campaigns_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT campaigns_max_uses_per_customer_check CHECK ((max_uses_per_customer > 0))
);


--
-- Name: consumed_events; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.consumed_events (
    id uuid NOT NULL,
    consumed_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: coupon_batches; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.coupon_batches (
    id uuid DEFAULT uuidv7() NOT NULL,
    campaign_id uuid NOT NULL,
    store_id uuid NOT NULL,
    quantity integer NOT NULL,
    created integer DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT coupon_batches_created_check CHECK ((created >= 0)),
    CONSTRAINT coupon_batches_not_exceeded CHECK ((created <= quantity)),
    CONSTRAINT coupon_batches_quantity_check CHECK (((quantity >= 1) AND (quantity <= 1000000)))
);


--
-- Name: coupon_claims; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.coupon_claims (
    id uuid DEFAULT uuidv7() NOT NULL,
    coupon_id uuid NOT NULL,
    redemption_id uuid NOT NULL,
    released_at timestamp with time zone
);


--
-- Name: coupons; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.coupons (
    id uuid DEFAULT uuidv7() NOT NULL,
    store_id uuid NOT NULL,
    campaign_id uuid NOT NULL,
    code text NOT NULL,
    single_use boolean NOT NULL,
    disabled_at timestamp with time zone,
    batch_id uuid,
    CONSTRAINT coupons_code_check CHECK ((code ~ '^[A-Z0-9-]{4,40}$'::text))
);


--
-- Name: limit_units; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.limit_units (
    id bigint NOT NULL,
    limit_id uuid NOT NULL,
    state text DEFAULT 'free'::text NOT NULL,
    redemption_id uuid,
    CONSTRAINT limit_units_state_check CHECK ((state = ANY (ARRAY['free'::text, 'reserved'::text, 'confirmed'::text]))),
    CONSTRAINT limit_units_taken_by_someone CHECK (((state = 'free'::text) = (redemption_id IS NULL)))
);


--
-- Name: limit_units_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.limit_units ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.limit_units_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: limit_usages; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.limit_usages (
    redemption_id uuid NOT NULL,
    limit_id uuid NOT NULL,
    amount bigint NOT NULL,
    CONSTRAINT limit_usages_amount_check CHECK ((amount > 0))
);


--
-- Name: limits; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.limits (
    id uuid DEFAULT uuidv7() NOT NULL,
    campaign_id uuid NOT NULL,
    kind text NOT NULL,
    customer_ref text,
    sku text,
    max bigint NOT NULL,
    reserved bigint DEFAULT 0 NOT NULL,
    confirmed bigint DEFAULT 0 NOT NULL,
    strategy text DEFAULT 'counter'::text NOT NULL,
    CONSTRAINT limits_confirmed_check CHECK ((confirmed >= 0)),
    CONSTRAINT limits_customer_matches_kind CHECK (((kind = 'uses_per_customer'::text) = (customer_ref IS NOT NULL))),
    CONSTRAINT limits_kind_check CHECK ((kind = ANY (ARRAY['uses'::text, 'uses_per_customer'::text, 'budget'::text, 'units'::text]))),
    CONSTRAINT limits_max_check CHECK ((max >= 0)),
    CONSTRAINT limits_not_exceeded CHECK (((reserved + confirmed) <= max)),
    CONSTRAINT limits_only_units_have_rows CHECK (((strategy = 'counter'::text) OR ((kind = 'units'::text) AND (max <= 100000)))),
    CONSTRAINT limits_reserved_check CHECK ((reserved >= 0)),
    CONSTRAINT limits_rows_have_no_counters CHECK (((strategy = 'counter'::text) OR ((reserved + confirmed) = 0))),
    CONSTRAINT limits_sku_matches_kind CHECK (((kind = 'units'::text) = (sku IS NOT NULL))),
    CONSTRAINT limits_strategy_check CHECK ((strategy = ANY (ARRAY['counter'::text, 'rows'::text])))
)
WITH (fillfactor='50');


--
-- Name: offers; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.offers (
    id uuid DEFAULT uuidv7() NOT NULL,
    campaign_version_id uuid NOT NULL,
    kind text NOT NULL,
    sku text,
    category text,
    min_subtotal bigint DEFAULT 0 NOT NULL,
    percent_bps integer,
    amount_off bigint,
    buy_quantity integer,
    pay_quantity integer,
    price bigint,
    CONSTRAINT offers_amount_off_check CHECK ((amount_off > 0)),
    CONSTRAINT offers_by_unit_need_a_product CHECK (((kind <> ALL (ARRAY['buy_x_pay_y'::text, 'flash_price'::text])) OR (sku IS NOT NULL))),
    CONSTRAINT offers_kind_check CHECK ((kind = ANY (ARRAY['percent'::text, 'amount_off'::text, 'buy_x_pay_y'::text, 'flash_price'::text]))),
    CONSTRAINT offers_min_subtotal_check CHECK ((min_subtotal >= 0)),
    CONSTRAINT offers_minimum_is_for_carts CHECK (((min_subtotal = 0) OR (num_nonnulls(sku, category) = 0))),
    CONSTRAINT offers_one_target CHECK ((num_nonnulls(sku, category) <= 1)),
    CONSTRAINT offers_pay_less_than_bought CHECK ((buy_quantity > pay_quantity)),
    CONSTRAINT offers_pay_quantity_check CHECK ((pay_quantity > 0)),
    CONSTRAINT offers_percent_bps_check CHECK (((percent_bps >= 1) AND (percent_bps <= 10000))),
    CONSTRAINT offers_price_check CHECK ((price >= 0)),
    CONSTRAINT offers_values_match_kind CHECK ((((kind = 'percent'::text) = (percent_bps IS NOT NULL)) AND ((kind = 'amount_off'::text) = (amount_off IS NOT NULL)) AND ((kind = 'buy_x_pay_y'::text) = (buy_quantity IS NOT NULL)) AND ((kind = 'buy_x_pay_y'::text) = (pay_quantity IS NOT NULL)) AND ((kind = 'flash_price'::text) = (price IS NOT NULL))))
);


--
-- Name: outbox_events; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.outbox_events (
    id uuid DEFAULT uuidv7() NOT NULL,
    kind text NOT NULL,
    key uuid NOT NULL,
    data jsonb NOT NULL,
    occurred_at timestamp with time zone DEFAULT now() NOT NULL,
    published_at timestamp with time zone,
    request_id text
);


--
-- Name: redemptions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.redemptions (
    id uuid DEFAULT uuidv7() NOT NULL,
    store_id uuid NOT NULL,
    idempotency_key text NOT NULL,
    request_hash text NOT NULL,
    customer_ref text NOT NULL,
    currency text NOT NULL,
    cart jsonb NOT NULL,
    explanation jsonb NOT NULL,
    subtotal bigint NOT NULL,
    discount bigint NOT NULL,
    total bigint NOT NULL,
    status text DEFAULT 'reserved'::text NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    settled_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    uses jsonb NOT NULL,
    CONSTRAINT redemptions_add_up CHECK ((total = (subtotal - discount))),
    CONSTRAINT redemptions_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT redemptions_discount_check CHECK ((discount >= 0)),
    CONSTRAINT redemptions_settled CHECK (((status = 'reserved'::text) = (settled_at IS NULL))),
    CONSTRAINT redemptions_status_check CHECK ((status = ANY (ARRAY['reserved'::text, 'confirmed'::text, 'released'::text, 'expired'::text]))),
    CONSTRAINT redemptions_subtotal_check CHECK ((subtotal >= 0)),
    CONSTRAINT redemptions_total_check CHECK ((total >= 0))
);


--
-- Name: schema_migrations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.schema_migrations (
    version character varying NOT NULL
);


--
-- Name: stores; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.stores (
    id uuid DEFAULT uuidv7() NOT NULL,
    name text NOT NULL,
    api_key_digest text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: ar_internal_metadata ar_internal_metadata_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ar_internal_metadata
    ADD CONSTRAINT ar_internal_metadata_pkey PRIMARY KEY (key);


--
-- Name: campaign_stats campaign_stats_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.campaign_stats
    ADD CONSTRAINT campaign_stats_pkey PRIMARY KEY (campaign_id, minute);


--
-- Name: campaign_versions campaign_versions_campaign_id_number_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.campaign_versions
    ADD CONSTRAINT campaign_versions_campaign_id_number_key UNIQUE (campaign_id, number);


--
-- Name: campaign_versions campaign_versions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.campaign_versions
    ADD CONSTRAINT campaign_versions_pkey PRIMARY KEY (id);


--
-- Name: campaigns campaigns_id_store_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.campaigns
    ADD CONSTRAINT campaigns_id_store_id_key UNIQUE (id, store_id);


--
-- Name: campaigns campaigns_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.campaigns
    ADD CONSTRAINT campaigns_pkey PRIMARY KEY (id);


--
-- Name: consumed_events consumed_events_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.consumed_events
    ADD CONSTRAINT consumed_events_pkey PRIMARY KEY (id);


--
-- Name: coupon_batches coupon_batches_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coupon_batches
    ADD CONSTRAINT coupon_batches_pkey PRIMARY KEY (id);


--
-- Name: coupon_claims coupon_claims_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coupon_claims
    ADD CONSTRAINT coupon_claims_pkey PRIMARY KEY (id);


--
-- Name: coupons coupons_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coupons
    ADD CONSTRAINT coupons_pkey PRIMARY KEY (id);


--
-- Name: coupons coupons_store_id_code_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coupons
    ADD CONSTRAINT coupons_store_id_code_key UNIQUE (store_id, code);


--
-- Name: limit_units limit_units_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.limit_units
    ADD CONSTRAINT limit_units_pkey PRIMARY KEY (id);


--
-- Name: limit_usages limit_usages_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.limit_usages
    ADD CONSTRAINT limit_usages_pkey PRIMARY KEY (redemption_id, limit_id);


--
-- Name: limits limits_one_of_each; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.limits
    ADD CONSTRAINT limits_one_of_each UNIQUE NULLS NOT DISTINCT (campaign_id, kind, customer_ref, sku);


--
-- Name: limits limits_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.limits
    ADD CONSTRAINT limits_pkey PRIMARY KEY (id);


--
-- Name: offers offers_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.offers
    ADD CONSTRAINT offers_pkey PRIMARY KEY (id);


--
-- Name: outbox_events outbox_events_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.outbox_events
    ADD CONSTRAINT outbox_events_pkey PRIMARY KEY (id);


--
-- Name: redemptions redemptions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.redemptions
    ADD CONSTRAINT redemptions_pkey PRIMARY KEY (id);


--
-- Name: redemptions redemptions_same_request_once; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.redemptions
    ADD CONSTRAINT redemptions_same_request_once UNIQUE (store_id, idempotency_key);


--
-- Name: schema_migrations schema_migrations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.schema_migrations
    ADD CONSTRAINT schema_migrations_pkey PRIMARY KEY (version);


--
-- Name: stores stores_api_key_digest_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stores
    ADD CONSTRAINT stores_api_key_digest_key UNIQUE (api_key_digest);


--
-- Name: stores stores_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stores
    ADD CONSTRAINT stores_pkey PRIMARY KEY (id);


--
-- Name: campaign_versions_one_published; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX campaign_versions_one_published ON public.campaign_versions USING btree (campaign_id) WHERE (status = 'published'::text);


--
-- Name: campaign_versions_running; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX campaign_versions_running ON public.campaign_versions USING btree (ends_at) WHERE (status = 'published'::text);


--
-- Name: campaigns_by_store; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX campaigns_by_store ON public.campaigns USING btree (store_id);


--
-- Name: consumed_events_by_age; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX consumed_events_by_age ON public.consumed_events USING btree (consumed_at);


--
-- Name: coupon_batches_unfinished; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX coupon_batches_unfinished ON public.coupon_batches USING btree (updated_at) WHERE (created < quantity);


--
-- Name: coupon_claims_by_redemption; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX coupon_claims_by_redemption ON public.coupon_claims USING btree (redemption_id);


--
-- Name: coupon_claims_one_active; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX coupon_claims_one_active ON public.coupon_claims USING btree (coupon_id) WHERE (released_at IS NULL);


--
-- Name: coupons_by_batch; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX coupons_by_batch ON public.coupons USING btree (batch_id, id) WHERE (batch_id IS NOT NULL);


--
-- Name: coupons_by_campaign; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX coupons_by_campaign ON public.coupons USING btree (campaign_id);


--
-- Name: limit_units_by_limit; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX limit_units_by_limit ON public.limit_units USING btree (limit_id, state);


--
-- Name: limit_units_by_redemption; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX limit_units_by_redemption ON public.limit_units USING btree (redemption_id) WHERE (redemption_id IS NOT NULL);


--
-- Name: limit_units_free; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX limit_units_free ON public.limit_units USING btree (limit_id) WHERE (state = 'free'::text);


--
-- Name: limit_usages_by_limit; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX limit_usages_by_limit ON public.limit_usages USING btree (limit_id);


--
-- Name: offers_by_category; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX offers_by_category ON public.offers USING btree (category) WHERE (category IS NOT NULL);


--
-- Name: offers_by_sku; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX offers_by_sku ON public.offers USING btree (sku) WHERE (sku IS NOT NULL);


--
-- Name: offers_by_version; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX offers_by_version ON public.offers USING btree (campaign_version_id);


--
-- Name: offers_one_for_the_cart; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX offers_one_for_the_cart ON public.offers USING btree (campaign_version_id) WHERE ((sku IS NULL) AND (category IS NULL));


--
-- Name: outbox_events_done; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX outbox_events_done ON public.outbox_events USING btree (published_at) WHERE (published_at IS NOT NULL);


--
-- Name: outbox_events_waiting; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX outbox_events_waiting ON public.outbox_events USING btree (id) WHERE (published_at IS NULL);


--
-- Name: redemptions_to_expire; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX redemptions_to_expire ON public.redemptions USING btree (expires_at) WHERE (status = 'reserved'::text);


--
-- Name: campaign_versions campaign_versions_protected; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER campaign_versions_protected BEFORE DELETE OR UPDATE ON public.campaign_versions FOR EACH ROW EXECUTE FUNCTION public.protect_published_version();


--
-- Name: limit_usages limit_usages_kept; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER limit_usages_kept BEFORE DELETE OR UPDATE OR TRUNCATE ON public.limit_usages FOR EACH STATEMENT EXECUTE FUNCTION public.reject_history_change();


--
-- Name: offers offers_protected; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER offers_protected BEFORE INSERT OR DELETE OR UPDATE ON public.offers FOR EACH ROW EXECUTE FUNCTION public.protect_published_offers();


--
-- Name: redemptions redemptions_kept; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER redemptions_kept BEFORE DELETE OR TRUNCATE ON public.redemptions FOR EACH STATEMENT EXECUTE FUNCTION public.reject_history_change();


--
-- Name: redemptions redemptions_protected; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER redemptions_protected BEFORE UPDATE ON public.redemptions FOR EACH ROW EXECUTE FUNCTION public.protect_redemption();


--
-- Name: campaign_versions campaign_versions_campaign_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.campaign_versions
    ADD CONSTRAINT campaign_versions_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES public.campaigns(id);


--
-- Name: campaigns campaigns_store_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.campaigns
    ADD CONSTRAINT campaigns_store_id_fkey FOREIGN KEY (store_id) REFERENCES public.stores(id);


--
-- Name: coupon_batches coupon_batches_campaign_id_store_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coupon_batches
    ADD CONSTRAINT coupon_batches_campaign_id_store_id_fkey FOREIGN KEY (campaign_id, store_id) REFERENCES public.campaigns(id, store_id);


--
-- Name: coupon_claims coupon_claims_coupon_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coupon_claims
    ADD CONSTRAINT coupon_claims_coupon_id_fkey FOREIGN KEY (coupon_id) REFERENCES public.coupons(id);


--
-- Name: coupon_claims coupon_claims_redemption_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coupon_claims
    ADD CONSTRAINT coupon_claims_redemption_id_fkey FOREIGN KEY (redemption_id) REFERENCES public.redemptions(id);


--
-- Name: coupons coupons_batch_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coupons
    ADD CONSTRAINT coupons_batch_id_fkey FOREIGN KEY (batch_id) REFERENCES public.coupon_batches(id);


--
-- Name: coupons coupons_campaign_id_store_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coupons
    ADD CONSTRAINT coupons_campaign_id_store_id_fkey FOREIGN KEY (campaign_id, store_id) REFERENCES public.campaigns(id, store_id);


--
-- Name: limit_units limit_units_limit_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.limit_units
    ADD CONSTRAINT limit_units_limit_id_fkey FOREIGN KEY (limit_id) REFERENCES public.limits(id);


--
-- Name: limit_units limit_units_redemption_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.limit_units
    ADD CONSTRAINT limit_units_redemption_id_fkey FOREIGN KEY (redemption_id) REFERENCES public.redemptions(id);


--
-- Name: limit_usages limit_usages_limit_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.limit_usages
    ADD CONSTRAINT limit_usages_limit_id_fkey FOREIGN KEY (limit_id) REFERENCES public.limits(id);


--
-- Name: limit_usages limit_usages_redemption_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.limit_usages
    ADD CONSTRAINT limit_usages_redemption_id_fkey FOREIGN KEY (redemption_id) REFERENCES public.redemptions(id);


--
-- Name: limits limits_campaign_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.limits
    ADD CONSTRAINT limits_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES public.campaigns(id);


--
-- Name: offers offers_campaign_version_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.offers
    ADD CONSTRAINT offers_campaign_version_id_fkey FOREIGN KEY (campaign_version_id) REFERENCES public.campaign_versions(id) ON DELETE CASCADE;


--
-- Name: redemptions redemptions_store_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.redemptions
    ADD CONSTRAINT redemptions_store_id_fkey FOREIGN KEY (store_id) REFERENCES public.stores(id);


--
-- PostgreSQL database dump complete
--

SET search_path TO "$user", public;

INSERT INTO "schema_migrations" (version) VALUES
('20261224070000'),
('20261224060000'),
('20261224050000'),
('20261224020000'),
('20261224010000'),
('20261223230000'),
('20261223210100'),
('20261223210000');

