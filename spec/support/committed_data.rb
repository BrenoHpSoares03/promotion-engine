# For tests with more than one connection, which have to see what the others committed. The tables are emptied after.
RSpec.shared_context "with committed data" do
  self.use_transactional_tests = false

  after do
    # Only the owner of the tables can do this, and only the tests need to.
    run(<<~SQL)
      ALTER TABLE redemptions DISABLE TRIGGER redemptions_kept;
      ALTER TABLE limit_usages DISABLE TRIGGER limit_usages_kept;
      TRUNCATE stores, outbox_events, consumed_events, campaign_stats CASCADE;
      ALTER TABLE redemptions ENABLE TRIGGER redemptions_kept;
      ALTER TABLE limit_usages ENABLE TRIGGER limit_usages_kept;
    SQL
  end

  def in_another_connection(&block)
    Thread.new { ActiveRecord::Base.connection_pool.with_connection(&block) }.tap { it.report_on_exception = false }
  end

  def wait_until_blocked
    Timeout.timeout(5) do
      sleep 0.01 until run("SELECT FROM pg_locks WHERE NOT granted").any?
    end
  end
end

RSpec.configure { |config| config.include_context "with committed data", :committed }
