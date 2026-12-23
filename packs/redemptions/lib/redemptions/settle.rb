module Redemptions
  # What happens to a reservation. The row is locked first, so a payment and an expiration at the same moment take turns,
  # and the second one sees what the first one did. Repeating a change is safe.
  class Settle
    def initialize(store_id, id)
      @store_id = store_id
      @id = id
    end

    def confirm
      change do |redemption|
        case redemption.status
        when "reserved" then LimitCounters.confirm(redemption.id)
        when "expired"
          CouponClaims.claim_again(redemption.id)
          LimitCounters.confirm_again(redemption.id)
        when "released" then refuse(redemption)
        end
        "confirmed"
      end
    end

    def release
      change do |redemption|
        case redemption.status
        when "reserved"
          CouponClaims.release([ redemption.id ])
          LimitCounters.release([ redemption.id ])
          "released"
        when "confirmed" then refuse(redemption)
        # An expired one already gave everything back.
        else redemption.status
        end
      end
    end

    private

    def change
      Redemption.transaction do
        redemption = Redemption.lock.find_by!(store_id: @store_id, id: @id)
        status = yield redemption
        unless redemption.status == status
          redemption.update!(status:, settled_at: Time.current)
          Announce.call(status, [ redemption.id ])
        end
        redemption
      end
    end

    def refuse(redemption)
      raise Refused.new(:already_settled, "This redemption was already #{redemption.status}", redemption_status: redemption.status)
    end
  end
end
