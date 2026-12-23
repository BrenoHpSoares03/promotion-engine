module Campaigns
  class Limit < ActiveRecord::Base
    has_many :units, class_name: "LimitUnit"

    after_create :create_units, if: :rows?

    def rows? = strategy == "rows"

    # With one row for each unit, the counters are always zero and the rows are counted instead.
    def reserved = rows? ? unit_counts.fetch("reserved", 0) : super
    def confirmed = rows? ? unit_counts.fetch("confirmed", 0) : super
    def left = max - reserved - confirmed

    private

    def unit_counts = @unit_counts ||= units.group(:state).count

    def create_units
      self.class.connection.exec_update(
        self.class.sanitize_sql([ "INSERT INTO limit_units (limit_id) SELECT ? FROM generate_series(1, ?)", id, max ])
      )
    end
  end
end
