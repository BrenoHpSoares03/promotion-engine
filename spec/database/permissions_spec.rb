require "rails_helper"

RSpec.describe "Permissions" do
  def as_role(role, sql)
    attempt do
      run("SET LOCAL ROLE #{role}")
      run(sql)
      run("RESET ROLE")
    end
  end

  it "let the API reserve and settle" do
    create_limit
    create_redemption

    expect { as_role("promotion_api", "UPDATE limits SET reserved = reserved + 1") }.not_to raise_error
    expect { as_role("promotion_api", "UPDATE redemptions SET status = 'confirmed', settled_at = now()") }.not_to raise_error
  end

  {
    "promotion_api" => [
      "UPDATE redemptions SET total = 0", "DELETE FROM redemptions", "UPDATE limit_usages SET amount = 1",
      "DELETE FROM limits", "UPDATE coupons SET code = 'FREE'", "UPDATE stores SET api_key_digest = 'mine'",
      "UPDATE outbox_events SET published_at = now()", "UPDATE campaign_stats SET discount = 0",
      "ALTER TABLE limits DROP CONSTRAINT limits_not_exceeded", "ALTER TABLE redemptions DISABLE TRIGGER ALL"
    ],
    "promotion_worker" => [ "UPDATE limits SET max = 1000000", "INSERT INTO campaigns DEFAULT VALUES", "SELECT * FROM stores" ],
    "promotion_publisher" => [ "UPDATE outbox_events SET data = '{}'", "DELETE FROM outbox_events", "SELECT * FROM redemptions" ],
    "promotion_monitor" => [ "UPDATE limits SET reserved = 0", "SELECT * FROM stores" ],
    "promotion_reporter" => [ "DELETE FROM consumed_events", "SELECT * FROM coupons" ]
  }.each do |role, statements|
    statements.each do |sql|
      it("do not let #{role} #{sql}") { expect { as_role(role, sql) }.to raise_error(ActiveRecord::StatementInvalid, /InsufficientPrivilege/) }
    end
  end
end
