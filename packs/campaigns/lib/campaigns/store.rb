module Campaigns
  class Store < ActiveRecord::Base
    IDS = StaleCache.new("store_by_key", fresh_for: 1.minute)

    def self.digest(api_key) = Digest::SHA256.hexdigest(api_key)

    # The key is long and random, so a plain hash is enough. A slow one is for passwords, which people choose.
    def self.create_with_key!(name)
      api_key = "pe_#{SecureRandom.urlsafe_base64(32)}"
      [ create!(name:, api_key_digest: digest(api_key)), api_key ]
    end

    def self.id_for_key(api_key)
      hash = digest(api_key)
      IDS.fetch(hash) { where(api_key_digest: hash).pick(:id) }.value
    end
  end
end
