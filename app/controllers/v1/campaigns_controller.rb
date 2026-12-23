module V1
  class CampaignsController < ApplicationController
    def index
      campaigns = scope.includes(:limits, versions: :offers).order(id: :desc).limit(50)
      campaigns = campaigns.where(id: ...params[:before]) if params[:before]
      render json: { campaigns: campaigns.map { CampaignJson.of(it) } }
    end

    def show = render_campaign(find)

    def create
      render_campaign(Campaigns::Campaign.draft!(store_id:, **input("NewCampaign")), :created)
    end

    def publish
      campaign = find
      campaign.publish!(input("Publication")[:version])
      render_campaign(campaign.reload)
    rescue Campaigns::NotADraft
      problem(409, "not_a_draft", "This version was already published. Create a new one")
    end

    def retire
      campaign = find
      campaign.retire!
      render_campaign(campaign.reload)
    end

    private

    def scope = Campaigns::Campaign.where(store_id:)
    def find = scope.find(params[:id])
    def render_campaign(campaign, status = :ok) = render(json: CampaignJson.of(campaign), status:)
  end
end
