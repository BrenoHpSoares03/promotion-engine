module Campaigns
  # Stops someone from trying codes until one works. It counts by customer, so one of them cannot block the others of
  # the same store. Without Redis there is no count, and coupons go on working.
  class CouponGuesses
    MAX = 10
    WINDOW = 10.minutes

    def initialize(store_id, customer_ref)
      @key = "coupon_guesses:#{store_id}:#{Digest::SHA256.hexdigest(customer_ref)}"
    end

    def blocked? = Rails.cache.read(@key, raw: true).to_i >= MAX

    def wrong! = Rails.cache.increment(@key, 1, expires_in: WINDOW)
  end
end
