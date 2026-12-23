class CreateLimitUnits < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      -- How a limit is counted: two counters in its row, or one row in limit_units for each unit.
      ALTER TABLE limits ADD strategy text NOT NULL DEFAULT 'counter' CHECK (strategy IN ('counter', 'rows')),
        ADD CONSTRAINT limits_only_units_have_rows CHECK (strategy = 'counter' OR (kind = 'units' AND max <= 100000)),
        ADD CONSTRAINT limits_rows_have_no_counters CHECK (strategy = 'counter' OR reserved + confirmed = 0);

      CREATE TABLE limit_units (
        id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
        limit_id      uuid NOT NULL REFERENCES limits,
        state         text NOT NULL DEFAULT 'free' CHECK (state IN ('free', 'reserved', 'confirmed')),
        redemption_id uuid REFERENCES redemptions,
        CONSTRAINT limit_units_taken_by_someone CHECK ((state = 'free') = (redemption_id IS NULL))
      );
      CREATE INDEX limit_units_free ON limit_units (limit_id) WHERE state = 'free';
      CREATE INDEX limit_units_by_limit ON limit_units (limit_id, state);
      CREATE INDEX limit_units_by_redemption ON limit_units (redemption_id) WHERE redemption_id IS NOT NULL;
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
