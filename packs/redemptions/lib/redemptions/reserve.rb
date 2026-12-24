module Redemptions
  # Holds everything that a cart uses for 10 minutes, or nothing at all.
  class Reserve
    Result = Data.define(:redemption, :replayed)

    # The total is the one that the customer saw.
    def initialize(store_id:, idempotency_key:, cart:, currency:, customer_ref:, total:, coupon: nil)
      @store_id = store_id
      @idempotency_key = idempotency_key
      @cart = cart
      @currency = currency
      @customer_ref = customer_ref
      @total = total
      @coupon_code = coupon
    end

    def call
      replay || first_time || replay
    end

    private

    # The answer to a repeated request is the first one, even if the campaign has ended since then.
    def replay
      redemption = Redemption.find_by(store_id: @store_id, idempotency_key: @idempotency_key) or return
      return Result.new(redemption:, replayed: true) if redemption.request_hash == request_hash

      raise Refused.new(:idempotency_key_reused, "This Idempotency-Key was used for a different request")
    end

    # The first request may have finished while this one was being refused, and its answer is the right one.
    def first_time
      reserve
    rescue Refused, Campaigns::CouponLookup::TooManyGuesses
      replay || raise
    end

    # Everything that only reads happens before the transaction, which keeps the locks short.
    # Returns nil if another request with the same key got there first.
    def reserve
      quote = current_quote
      if quote.total != @total
        raise Refused.new(:price_changed, "The total is no longer the one that the customer saw", quote:)
      end
      usages = Limits.usages(quote.uses, @customer_ref)
      Limits.refuse_if_sold_out(usages)

      Redemption.transaction do
        id = insert_redemption(quote) or next
        CouponClaims.claim(id, quote.coupon) if quote.coupon&.single_use
        Announce.call("reserved", [ id ])
        # Last, because this is what other customers wait for.
        Limits.take(id, usages)
        Result.new(redemption: Redemption.find(id), replayed: false)
      end
    end

    # Never from the cache, because this price is a promise.
    def current_quote
      lookup = Campaigns::CouponLookup.call(store_id: @store_id, code: @coupon_code, customer_ref: @customer_ref)
      running = Campaigns::Running.for_cart(@store_id, @currency, @cart, coupon: lookup[:coupon])
      Campaigns::CartQuote.new(@cart, running:, currency: @currency, **lookup)
    end

    # Waits for a transaction that is using the same key, and inserts nothing if it commits.
    def insert_redemption(quote)
      Redemption.insert_all(
        [ {
          store_id: @store_id, idempotency_key: @idempotency_key, request_hash:, customer_ref: @customer_ref,
          currency: @currency, cart: @cart.lines.map(&:to_h), explanation: quote.as_json,
          uses: quote.uses.map(&:to_h),
          subtotal: quote.subtotal, discount: quote.discount, total: quote.total,
          expires_at: Redemption::HELD_FOR.from_now
        } ],
        unique_by: %i[store_id idempotency_key], returning: :id, record_timestamps: false
      ).rows.dig(0, 0)
    end

    def request_hash
      @request_hash ||= Digest::SHA256.hexdigest(
        [ @currency, @customer_ref, @total, @coupon_code, @cart.lines.map(&:to_h) ].to_json
      )
    end
  end
end
