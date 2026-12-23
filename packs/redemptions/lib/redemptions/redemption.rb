module Redemptions
  class Redemption < ActiveRecord::Base
    HELD_FOR = ENV.fetch("HOLD_SECONDS", 600).to_i.seconds

    def as_json(*)
      explanation.merge(slice(:id, :status, :customer_ref, :expires_at, :settled_at))
    end
  end
end
