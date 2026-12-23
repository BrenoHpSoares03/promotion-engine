module Pricing
  # Why an offer or a coupon was left out: better_offer, no_effect or minimum_not_reached.
  Refusal = Data.define(:id, :sku, :reason)
end
