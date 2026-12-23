module V1
  # Reserves nothing. The price is only guaranteed by a redemption.
  class QuotesController < ApplicationController
    def create
      body = input("Cart")
      cart = CartInput.build(body)
      running = Campaigns::Running.from_cache(store_id, body[:currency])
      quote = Campaigns::CartQuote.new(cart, running:, currency: body[:currency], **coupon_for(body))
      Metrics::ESTIMATES.increment if running.estimate
      render json: quote
    end

    private

    def coupon_for(body)
      Campaigns::CouponLookup.call(store_id:, code: body[:coupon], customer_ref: body[:customer_ref])
    rescue *DatabaseOutage::ERRORS
      { coupon_code: body[:coupon], coupon_problem: :unavailable }
    end
  end
end
