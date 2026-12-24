module Redemptions
  # A limit has one row for each unit. Each reservation takes rows that nobody else is taking, so none of them waits.
  # Rows only change when there are enough of them, so a cart that asks for too many does not hide the ones that are left.
  # The price is that the last unit can look sold out while someone holds it in a transaction that will be undone.
  module UnitRows
    class << self
      def take(redemption_id, usages)
        usages.sort_by(&:limit_id).flat_map do |usage|
          Statement.execute(<<~SQL, redemption_id:, limit_id: usage.limit_id, amount: usage.amount)
            WITH free AS MATERIALIZED (
              SELECT id FROM limit_units WHERE limit_id = :limit_id AND state = 'free'
              LIMIT :amount FOR UPDATE SKIP LOCKED
            ), taken AS (
              UPDATE limit_units SET state = 'reserved', redemption_id = :redemption_id
              FROM free WHERE limit_units.id = free.id AND (SELECT count(*) FROM free) = :amount RETURNING 1
            )
            INSERT INTO limit_usages (redemption_id, limit_id, amount)
            SELECT :redemption_id, :limit_id, :amount WHERE (SELECT count(*) FROM taken) = :amount
            RETURNING limit_id
          SQL
        end
      end

      def confirm(redemption_id)
        Campaigns::LimitUnit.where(redemption_id:, state: "reserved").update_all(state: "confirmed")
      end

      def release(redemption_ids)
        Campaigns::LimitUnit.where(redemption_id: redemption_ids, state: "reserved")
                            .update_all(state: "free", redemption_id: nil)
      end

      # Returns the limits that had enough units. The caller undoes everything if one did not.
      def confirm_again(redemption_id)
        usages = Campaigns::Limit.joins("JOIN limit_usages ON limit_usages.limit_id = limits.id").order(:id)
                                 .where(strategy: "rows", limit_usages: { redemption_id: }).pluck(:id, "limit_usages.amount")
        usages.select do |limit_id, amount|
          free = Campaigns::LimitUnit.where(limit_id:, state: "free").limit(amount).lock("FOR UPDATE SKIP LOCKED").pluck(:id)
          free.size == amount && Campaigns::LimitUnit.where(id: free).update_all(state: "confirmed", redemption_id:)
        end.map(&:first)
      end
    end
  end
end
