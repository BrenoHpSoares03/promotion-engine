require "rails_helper"

RSpec.describe "Redemptions in the database" do
  describe "a limit" do
    it "is never exceeded, however the use is split" do
      limit_id = create_limit(max: 10, reserved: 4, confirmed: 6)

      %w[reserved confirmed].each do |column|
        expect { attempt { run("UPDATE limits SET #{column} = #{column} + 1 WHERE id = '#{limit_id}'") } }
          .to refuse_with("limits_not_exceeded")
      end
    end

    it "cannot drop below what was already used" do
      create_limit(max: 10, confirmed: 6)

      expect { run("UPDATE limits SET max = 5") }.to refuse_with("limits_not_exceeded")
    end

    it "cannot give back more than was taken" do
      create_limit

      expect { run("UPDATE limits SET reserved = -1") }.to refuse_with("limits_reserved_check")
    end

    it "exists once for each thing that it limits" do
      campaign_id = create_campaign
      create_limit(campaign_id:)
      create_limit(campaign_id:, kind: "uses_per_customer", customer_ref: "ana")
      create_limit(campaign_id:, kind: "uses_per_customer", customer_ref: "bruno")

      expect { attempt { create_limit(campaign_id:) } }.to refuse_with("limits_one_of_each")
      expect { attempt { create_limit(campaign_id:, kind: "uses_per_customer", customer_ref: "ana") } }
        .to refuse_with("limits_one_of_each")
    end

    it "names a customer or a product only when its kind needs one" do
      expect { attempt { create_limit(customer_ref: "ana") } }.to refuse_with("limits_customer_matches_kind")
      expect { attempt { create_limit(kind: "units") } }.to refuse_with("limits_sku_matches_kind")
    end
  end

  describe "a redemption" do
    it "happens once for each idempotency key of a store" do
      store_id = create_store
      create_redemption(store_id:, idempotency_key: "order-1")

      expect(create_redemption(store_id: create_store, idempotency_key: "order-1")).to be_present
      expect { create_redemption(store_id:, idempotency_key: "order-1") }.to refuse_with("redemptions_same_request_once")
    end

    it "has to add up, and never pays the customer" do
      expect { attempt { create_redemption(total: 20_699) } }.to refuse_with("redemptions_add_up")
      expect { attempt { create_redemption(subtotal: 100, discount: 200, total: -100) } }
        .to refuse_with("redemptions_total_check")
    end

    allowed = { "reserved" => %w[confirmed released expired], "expired" => %w[confirmed] }
    %w[reserved confirmed released expired].repeated_permutation(2) do |from, to|
      possible = allowed.fetch(from, []).include?(to)

      it "#{possible ? "can" : "cannot"} go from #{from} to #{to}" do
        create_redemption(status: from, settled_at: (Time.current unless from == "reserved"))
        change = -> { run("UPDATE redemptions SET status = '#{to}', settled_at = #{to == "reserved" ? "NULL" : "now()"}") }

        possible ? expect(&change).not_to(raise_error) : expect(&change).to(refuse_with("cannot go from"))
      end
    end

    it "keeps the price that the customer saw" do
      create_redemption

      [ "UPDATE redemptions SET discount = 0, total = subtotal",
        "UPDATE redemptions SET explanation = '{}', status = 'confirmed', settled_at = now()"
      ].each { |sql| expect { attempt { run(sql) } }.to refuse_with("can only change its status") }
      expect { attempt { run("DELETE FROM redemptions") } }.to refuse_with("keeps its history")
    end
  end

  it "keeps what each redemption used" do
    insert_usage = "INSERT INTO limit_usages VALUES ('#{create_redemption}', '#{create_limit}', 1)"
    run(insert_usage)

    [ "UPDATE limit_usages SET amount = 2", "DELETE FROM limit_usages" ]
      .each { |sql| expect { attempt { run(sql) } }.to refuse_with("keeps its history") }
  end

  it "lets a single-use coupon back only after it is released" do
    coupon_id = create_coupon
    insert(:coupon_claims, coupon_id:, redemption_id: create_redemption)
    second = create_redemption

    expect { attempt { insert(:coupon_claims, coupon_id:, redemption_id: second) } }.to refuse_with("coupon_claims_one_active")
    run("UPDATE coupon_claims SET released_at = now()")
    expect(insert(:coupon_claims, coupon_id:, redemption_id: second)).to be_present
  end
end
