module V1
  class CouponBatchesController < ApplicationController
    PAGE = 1000

    # The coupons are created in the background. If the queue is down, the maintenance process starts it later.
    def create
      campaign = Campaigns::Campaign.where(store_id:).find(params[:campaign_id])
      batch = Campaigns::CouponBatch.create!(store_id:, campaign_id: campaign.id, **input("NewCouponBatch"))
      begin
        Campaigns::CreateCouponsJob.perform_async(batch.id)
      rescue RedisClient::CannotConnectError => error
        logger.warn("coupon batch #{batch.id} waits for the queue: #{error.message}")
      end
      render json: batch_json(batch), status: :accepted
    end

    def show = render(json: batch_json(find))

    def coupons
      page = find.coupons.order(:id).limit(PAGE)
      page = page.where(id: (params[:after]..)).where.not(id: params[:after]) if params[:after]
      rows = page.pluck(:id, :code)
      render json: { codes: rows.map(&:last), next: (rows.last.first if rows.size == PAGE) }
    end

    private

    def find = Campaigns::CouponBatch.find_by!(store_id:, id: params[:id])
    def batch_json(batch) = batch.slice(:id, :campaign_id, :quantity, :created)
  end
end
