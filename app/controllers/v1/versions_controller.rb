module V1
  class VersionsController < ApplicationController
    def create
      campaign = Campaigns::Campaign.where(store_id:).find(params[:campaign_id])
      campaign.add_version!(**input("CampaignVersion"))
      render json: CampaignJson.of(campaign.reload), status: :created
    end
  end
end
