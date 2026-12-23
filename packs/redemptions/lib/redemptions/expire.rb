module Redemptions
  # Gives back what expired reservations held. It looks for them in the database, so no lost job can leave one behind.
  module Expire
    # Returns how many expired. Skips the ones that are being confirmed or that another process is expiring.
    def self.batch(size: 200)
      Redemption.transaction do
        due = Redemption.where(status: "reserved", expires_at: ..Time.current).order(:expires_at).limit(size)
                        .lock("FOR UPDATE SKIP LOCKED").pluck(:id)
        next 0 if due.empty?

        Redemption.where(id: due).update_all(status: "expired", settled_at: Time.current)
        CouponClaims.release(due)
        Announce.call("expired", due)
        LimitCounters.release(due)
        due.size
      end
    end
  end
end
