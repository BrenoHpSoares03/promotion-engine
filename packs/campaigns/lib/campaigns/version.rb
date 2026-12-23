module Campaigns
  class Version < ActiveRecord::Base
    self.table_name = "campaign_versions"

    has_many :offers, -> { order(:id) }, foreign_key: :campaign_version_id
  end
end
