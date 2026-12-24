module Redemptions
  # Gives back what expired reservations held. It looks for them in the database, so no lost job can leave one behind.
  module Expire
    class << self
      # Returns how many expired. If one of them cannot give back what it holds, because someone changed a counter by
      # hand, the others still do. The monitor rings an alarm for the counter.
      def batch(size: 200)
        expire(due.limit(size))
      rescue ActiveRecord::StatementInvalid => error
        raise unless error.cause.is_a?(PG::CheckViolation)

        due.limit(size).pluck(:id).sum { expire_alone(it) }
      end

      private

      def due = Redemption.where(status: "reserved", expires_at: ..Time.current).order(:expires_at)

      # Skips the ones that are being confirmed or that another process is expiring.
      def expire(redemptions)
        Redemption.transaction do
          ids = redemptions.lock("FOR UPDATE SKIP LOCKED").pluck(:id)
          next 0 if ids.empty?

          Redemption.where(id: ids).update_all(status: "expired", settled_at: Time.current)
          CouponClaims.release(ids)
          Announce.call("expired", ids)
          Limits.release(ids)
          ids.size
        end
      end

      def expire_alone(id)
        expire(due.where(id:))
      rescue ActiveRecord::StatementInvalid => error
        raise unless error.cause.is_a?(PG::CheckViolation)

        Rails.logger.error("reservation #{id} cannot expire, because a limit has less than it holds")
        0
      end
    end
  end
end
