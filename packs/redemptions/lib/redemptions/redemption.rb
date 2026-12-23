module Redemptions
  class Redemption < ActiveRecord::Base
    HELD_FOR = 10.minutes

    def as_json(*)
      explanation.merge(slice(:id, :status, :customer_ref, :expires_at, :settled_at))
    end
  end
end
