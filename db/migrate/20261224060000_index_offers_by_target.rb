class IndexOffersByTarget < ActiveRecord::Migration[8.1]
  # A reservation reads only the offers of its products, however many campaigns the store has.
  def change
    add_index :offers, :sku, where: "sku IS NOT NULL", name: "offers_by_sku"
    add_index :offers, :category, where: "category IS NOT NULL", name: "offers_by_category"
  end
end
