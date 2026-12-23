module Campaigns
  # Finds the coupon of a cart, or tells why it cannot be used.
  class CouponLookup
    TooManyGuesses = Class.new(StandardError)

    def self.call(store_id:, code:, customer_ref:)
      return {} if code.nil?

      guesses = CouponGuesses.new(store_id, customer_ref)
      raise TooManyGuesses if guesses.blocked?

      coupon = Coupon.enabled.find_by(store_id:, code: code.upcase)
      guesses.wrong! unless coupon
      { coupon_code: code.upcase, coupon:, coupon_problem: (:unknown unless coupon) }
    end
  end
end
