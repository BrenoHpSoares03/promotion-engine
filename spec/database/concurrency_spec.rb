require "rails_helper"

RSpec.describe "Two connections at once" do
  # Each connection needs to see what the other one committed.
  self.use_transactional_tests = false

  after { run("TRUNCATE stores, campaigns, campaign_versions, offers, limits, coupons CASCADE") }

  around do |example|
    # Only the owner of the tables can do this, and only the tests need to.
    run("ALTER TABLE redemptions DISABLE TRIGGER redemptions_kept; ALTER TABLE limit_usages DISABLE TRIGGER limit_usages_kept")
    example.run
  ensure
    run("ALTER TABLE redemptions ENABLE TRIGGER redemptions_kept; ALTER TABLE limit_usages ENABLE TRIGGER limit_usages_kept")
  end

  def in_another_connection(&block)
    Thread.new { ActiveRecord::Base.connection_pool.with_connection(&block) }.tap { it.report_on_exception = false }
  end

  def wait_until_blocked
    Timeout.timeout(5) do
      sleep 0.01 until run("SELECT FROM pg_locks WHERE NOT granted").any?
    end
  end

  it "cannot add an offer to a version that is being published" do
    version_id = create_version
    late_offer = nil

    connection.transaction do
      publish(version_id)
      late_offer = in_another_connection do |other|
        insert(:offers, connection: other, campaign_version_id: version_id, kind: "percent", percent_bps: 9000)
      end
      wait_until_blocked
    end

    expect { late_offer.value }.to refuse_with("were published")
  end

  it "gives the last unit to one of them" do
    limit_id = create_limit(max: 1)
    take = "UPDATE limits SET reserved = reserved + 1 WHERE id = '#{limit_id}' AND reserved + confirmed < max RETURNING id"
    second = nil

    connection.transaction do
      expect(run(take).size).to eq(1)
      second = in_another_connection { |other| run(take, connection: other) }
      wait_until_blocked
    end

    expect(second.value).to be_empty
  end
end
