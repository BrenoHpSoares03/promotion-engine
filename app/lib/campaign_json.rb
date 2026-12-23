module CampaignJson
  OFFER = %i[id kind sku category min_subtotal percent_bps amount_off buy_quantity pay_quantity price].freeze

  def self.of(campaign)
    campaign.slice(:id, :name, :currency, :max_uses_per_customer).merge(
      limits: campaign.limits.map { it.slice(:kind, :sku, :strategy, :max, :reserved, :confirmed).compact },
      versions: campaign.versions.map do |version|
        version.slice(:number, :status, :starts_at, :ends_at).merge(offers: version.offers.map { it.slice(*OFFER).compact })
      end
    )
  end
end
