module Admin
  class CampaignsController < BaseController
    def index
      @campaigns = Campaigns::Campaign.includes(:store, :versions, :limits).order(id: :desc).limit(50)
    end

    def show = load_campaign

    # The part that changes by itself.
    def live
      load_campaign
      render layout: false
    end

    def new = @form = CampaignForm.new({})

    def create
      @form = CampaignForm.new(params.fetch(:campaign, {}).permit(*CampaignForm::FIELDS).to_h)
      campaign = @form.save
      return render(:new, status: :unprocessable_content) unless campaign

      redirect_to admin_campaign_path(campaign), notice: "Draft created. Nobody gets the discount until you publish it."
    end

    def publish
      campaign = Campaigns::Campaign.find(params[:id])
      campaign.publish!(params[:version].to_i)
      redirect_to admin_campaign_path(campaign), notice: "Published."
    rescue Campaigns::NotADraft
      redirect_to admin_campaign_path(campaign), alert: "Someone already published this version."
    end

    def retire
      campaign = Campaigns::Campaign.find(params[:id])
      campaign.retire!
      redirect_to admin_campaign_path(campaign), notice: "Ended. Existing reservations can still be confirmed."
    end

    private

    def load_campaign
      @campaign = Campaigns::Campaign.includes(:limits, versions: :offers).find(params[:id])
      @report = Reporting::CampaignStats.report(@campaign.id, since: 59.minutes.ago.beginning_of_minute)
    end
  end
end
