class LimitCartOffers < ActiveRecord::Migration[8.1]
  # A coupon gives the cart offer of its campaign, so there can be only one.
  def change
    add_index :offers, :campaign_version_id, unique: true, where: "sku IS NULL AND category IS NULL",
                                             name: "offers_one_for_the_cart"
  end
end
