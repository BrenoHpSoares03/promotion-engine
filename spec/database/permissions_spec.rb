require "rails_helper"

RSpec.describe "Permissions of the application" do
  def as_the_application(sql)
    attempt do
      run("SET LOCAL ROLE promotion_app")
      run(sql)
      run("RESET ROLE")
    end
  end

  it "can reserve and settle" do
    create_limit
    create_redemption

    expect { as_the_application("UPDATE limits SET reserved = reserved + 1") }.not_to raise_error
    expect { as_the_application("UPDATE redemptions SET status = 'confirmed', settled_at = now()") }.not_to raise_error
  end

  [
    "UPDATE redemptions SET total = 0",
    "DELETE FROM redemptions",
    "UPDATE limit_usages SET amount = 1",
    "DELETE FROM limits",
    "UPDATE coupons SET code = 'FREE'",
    "UPDATE stores SET api_key_digest = 'mine'",
    "ALTER TABLE limits DROP CONSTRAINT limits_not_exceeded",
    "ALTER TABLE redemptions DISABLE TRIGGER ALL"
  ].each do |sql|
    it("cannot #{sql}") { expect { as_the_application(sql) }.to raise_error(ActiveRecord::StatementInvalid, /InsufficientPrivilege/) }
  end
end
