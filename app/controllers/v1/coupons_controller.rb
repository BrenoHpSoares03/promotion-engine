module V1
  class CouponsController < ApplicationController
    def create
      campaign = Campaigns::Campaign.where(store_id:).find(params[:campaign_id])
      raise Campaigns::NoCartOffer unless campaign.cart_offer?

      coupon = campaign.coupons.create!(store_id:, **input("NewCoupon"))
      render json: coupon.slice(:id, :code, :single_use), status: :created
    rescue ActiveRecord::RecordNotUnique
      problem(409, "code_taken", "The store already has a coupon with this code")
    end
  end
end
