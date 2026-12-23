module Campaigns
  class Coupon < ActiveRecord::Base
    scope :enabled, -> { where(disabled_at: nil) }
  end
end
