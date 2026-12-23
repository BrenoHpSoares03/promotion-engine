module Redemptions
  # A single-use coupon belongs to one reservation at a time. A unique index decides between two that arrive together.
  module CouponClaims
    class Claim < ActiveRecord::Base
      self.table_name = "coupon_claims"
    end

    def self.claim(redemption_id, coupon) = insert(redemption_id, coupon.id)

    # For a reservation that expired and was paid after all.
    def self.claim_again(redemption_id)
      coupon_id = Claim.where(redemption_id:).pick(:coupon_id)
      insert(redemption_id, coupon_id) if coupon_id
    end

    def self.release(redemption_ids)
      Claim.where(redemption_id: redemption_ids, released_at: nil).update_all(released_at: Time.current)
    end

    def self.insert(redemption_id, coupon_id)
      return if Claim.insert_all([ { coupon_id:, redemption_id: } ], returning: :id).any?

      raise Refused.new(:coupon_used, "This coupon was already used")
    end
    private_class_method :insert
  end
end
