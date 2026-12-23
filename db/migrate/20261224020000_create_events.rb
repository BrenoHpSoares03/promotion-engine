class CreateEvents < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      -- What each campaign gave to the cart: [{"campaign_id", "discount", "units": {"sku": 2}}].
      ALTER TABLE redemptions ADD uses jsonb NOT NULL DEFAULT '[]';
      ALTER TABLE redemptions ALTER uses DROP DEFAULT;

      -- Events wait here for Kafka. Each one is written in the transaction that it tells about.
      CREATE TABLE outbox_events (
        id           uuid PRIMARY KEY DEFAULT uuidv7(),
        kind         text NOT NULL,
        -- Events with the same key keep their order in Kafka.
        key          uuid NOT NULL,
        data         jsonb NOT NULL,
        occurred_at  timestamptz NOT NULL DEFAULT now(),
        published_at timestamptz
      );
      CREATE INDEX outbox_events_waiting ON outbox_events (id) WHERE published_at IS NULL;
      CREATE INDEX outbox_events_done ON outbox_events (published_at) WHERE published_at IS NOT NULL;

      -- Kafka can deliver an event more than once. The ones listed here were already counted.
      CREATE TABLE consumed_events (
        id          uuid PRIMARY KEY,
        consumed_at timestamptz NOT NULL DEFAULT now()
      );
      CREATE INDEX consumed_events_by_age ON consumed_events (consumed_at);

      CREATE TABLE campaign_stats (
        campaign_id        uuid NOT NULL,
        minute             timestamptz NOT NULL,
        reserved           bigint NOT NULL DEFAULT 0,
        confirmed          bigint NOT NULL DEFAULT 0,
        released           bigint NOT NULL DEFAULT 0,
        expired            bigint NOT NULL DEFAULT 0,
        -- Only what was confirmed.
        discount           bigint NOT NULL DEFAULT 0,
        PRIMARY KEY (campaign_id, minute)
      );
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
