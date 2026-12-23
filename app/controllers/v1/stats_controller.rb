module V1
  # Counted from the events, so it can be a few seconds late. The limits of a campaign are always exact.
  class StatsController < ApplicationController
    def show
      campaign = Campaigns::Campaign.where(store_id:).find(params[:campaign_id])
      render json: Reporting::CampaignStats.report(campaign.id, since: 1.day.ago)
    end
  end
end
