module Campaigns
  class Campaign < ActiveRecord::Base
    belongs_to :store
    has_many :versions, -> { order(:number) }
    has_many :limits, -> { where(customer_ref: nil).order(:kind, :sku) }
    has_many :coupons

    # Takes the attributes that the API accepts.
    def self.draft!(store_id:, version:, limits: {}, **attributes)
      transaction do
        campaign = create!(store_id:, **attributes)
        campaign.limits.create!([
          ({ kind: "uses", max: limits[:uses] } if limits[:uses]),
          ({ kind: "budget", max: limits[:budget] } if limits[:budget]),
          *limits.fetch(:units, []).map { |unit| { kind: "units", **unit } }
        ].compact)
        campaign.add_version!(**version)
        campaign
      end
    end

    # The lock on the campaign gives each version its own number.
    def add_version!(offers:, **period)
      with_lock do
        version = versions.create!(number: versions.maximum(:number).to_i + 1, **period)
        version.offers.create!(offers)
        version
      end
    end

    # The database accepts one published version at a time, so the previous one is retired first.
    def publish!(number)
      with_lock do
        draft = versions.find_by!(number:)
        raise NotADraft unless draft.status == "draft"

        versions.where(status: "published").update_all(status: "retired")
        draft.update!(status: "published")
        Events::Outbox.add("campaign.published", key: id, data: { campaign_id: id, store_id:, name:, version: number })
      end
      Running.forget(store_id)
    end

    def retire!
      versions.where(status: "published").update_all(status: "retired")
      Running.forget(store_id)
    end
  end
end
