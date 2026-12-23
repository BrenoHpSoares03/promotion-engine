require "rails_helper"

RSpec.describe "Campaigns in the database" do
  describe "a version" do
    it "has to end after it starts" do
      expect { create_version(ends_at: "2026-11-27") }.to refuse_with("campaign_versions_period")
    end

    it "is the only one published in its campaign" do
      campaign_id = create_campaign
      publish(create_version(campaign_id:, number: 1))
      second = create_version(campaign_id:, number: 2)

      expect { attempt { publish(second) } }.to refuse_with("campaign_versions_one_published")
    end

    it "can change while it is a draft" do
      version_id = create_version

      expect { run("UPDATE campaign_versions SET ends_at = '2026-11-30' WHERE id = '#{version_id}'") }.not_to raise_error
      expect { run("DELETE FROM campaign_versions WHERE id = '#{version_id}'") }.not_to raise_error
    end

    it "can only be retired after it was published" do
      version_id = create_version
      publish(version_id)

      [
        "UPDATE campaign_versions SET ends_at = '2026-11-30'",
        "UPDATE campaign_versions SET status = 'draft'",
        "UPDATE campaign_versions SET status = 'retired', ends_at = '2026-11-30'",
        "DELETE FROM campaign_versions"
      ].each { |sql| expect { attempt { run(sql) } }.to refuse_with("can only be retired") }

      run("UPDATE campaign_versions SET status = 'retired'")
      expect { publish(version_id) }.to refuse_with("can only be retired")
    end
  end

  describe "an offer" do
    {
      "a percentage off a product" => { kind: "percent", percent_bps: 2000, sku: "SHIRT" },
      "an amount off a category" => { kind: "amount_off", amount_off: 1500, category: "shoes" },
      "three for the price of two" => { kind: "buy_x_pay_y", buy_quantity: 3, pay_quantity: 2, sku: "SOCKS" },
      "a flash price" => { kind: "flash_price", price: 15_000, sku: "SHOE" },
      "a percentage off a cart above a minimum" => { kind: "percent", percent_bps: 1000, min_subtotal: 10_000 }
    }.each do |description, values|
      it("accepts #{description}") { expect(create_offer(**values)).to be_present }
    end

    {
      "more than 100%" => [ { kind: "percent", percent_bps: 10_001 }, "offers_percent_bps_check" ],
      "a kind without its value" => [ { kind: "percent" }, "offers_values_match_kind" ],
      "a value of another kind" => [ { kind: "percent", percent_bps: 1000, price: 100 }, "offers_values_match_kind" ],
      "pay three for two" => [ { kind: "buy_x_pay_y", buy_quantity: 2, pay_quantity: 3, sku: "SOCKS" }, "offers_pay_less_than_bought" ],
      "a flash price for a whole cart" => [ { kind: "flash_price", price: 100 }, "offers_by_unit_need_a_product" ],
      "a product and a category" => [ { kind: "percent", percent_bps: 1000, sku: "SHIRT", category: "shoes" }, "offers_one_target" ],
      "a cart minimum for one product" => [ { kind: "percent", percent_bps: 1000, sku: "SHIRT", min_subtotal: 100 }, "offers_minimum_is_for_carts" ]
    }.each do |description, (values, constraint)|
      it("refuses #{description}") { expect { create_offer(**values) }.to refuse_with(constraint) }
    end

    it "is frozen with its version" do
      version_id = create_version
      create_offer(campaign_version_id: version_id)
      draft_id = create_version(campaign_id: create_campaign)
      create_offer(campaign_version_id: draft_id)
      publish(version_id)

      expect { attempt { create_offer(campaign_version_id: version_id) } }.to refuse_with("were published")
      expect { attempt { run("DELETE FROM offers WHERE campaign_version_id = '#{version_id}'") } }.to refuse_with("were published")
      [ "SET percent_bps = 9000 WHERE campaign_version_id = '#{version_id}'",
        "SET campaign_version_id = '#{version_id}' WHERE campaign_version_id = '#{draft_id}'",
        "SET campaign_version_id = '#{draft_id}' WHERE campaign_version_id = '#{version_id}'"
      ].each { |change| expect { attempt { run("UPDATE offers #{change}") } }.to refuse_with("were published") }
    end

    it "goes away with a draft" do
      version_id = create_version
      create_offer(campaign_version_id: version_id)
      run("DELETE FROM campaign_versions WHERE id = '#{version_id}'")

      expect(run("SELECT * FROM offers")).to be_empty
    end
  end

  it "keeps a coupon in the store of its campaign" do
    expect { create_coupon(store_id: create_store, campaign_id: create_campaign) }.to refuse_with("coupons_campaign_id_store_id_fkey")
  end

  it "has each coupon code once per store" do
    store_id = create_store
    create_coupon(store_id:)

    expect(create_coupon(store_id: create_store)).to be_present
    expect { create_coupon(store_id:) }.to refuse_with("coupons_store_id_code_key")
  end
end
