class CreateCouponBatches < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      CREATE TABLE coupon_batches (
        id          uuid PRIMARY KEY DEFAULT uuidv7(),
        campaign_id uuid NOT NULL,
        store_id    uuid NOT NULL,
        quantity    integer NOT NULL CHECK (quantity BETWEEN 1 AND 1000000),
        created     integer NOT NULL DEFAULT 0 CHECK (created >= 0),
        created_at  timestamptz NOT NULL DEFAULT now(),
        updated_at  timestamptz NOT NULL DEFAULT now(),
        FOREIGN KEY (campaign_id, store_id) REFERENCES campaigns (id, store_id),
        CONSTRAINT coupon_batches_not_exceeded CHECK (created <= quantity)
      );
      CREATE INDEX coupon_batches_unfinished ON coupon_batches (updated_at) WHERE created < quantity;

      ALTER TABLE coupons ADD batch_id uuid REFERENCES coupon_batches;
      CREATE INDEX coupons_by_batch ON coupons (batch_id, id) WHERE batch_id IS NOT NULL;
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
