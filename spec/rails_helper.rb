ENV["RAILS_ENV"] = "test"
ENV["EVENTS_TOPIC"] = "promotion-events-test"
require "simplecov"
SimpleCov.start do
  enable_coverage :branch
  skip "/spec/"
  skip "/config/"
  # Has tests and a minimum of its own.
  skip "/packs/pricing/"
  # Running a single file cannot cover the application.
  minimum_coverage line: 95, branch: 90 if ENV["CI"]
end

require_relative "../config/environment"
abort("The tests erase their database, so they only run in the test environment") unless Rails.env.test?
require "rspec/rails"

Dir[Rails.root.join("spec/support/**/*.rb")].sort.each { |file| require file }
ActiveRecord::Migration.maintain_test_schema!

RSpec.configure do |config|
  config.use_transactional_fixtures = true
  config.order = :random
  Kernel.srand config.seed
  config.disable_monkey_patching!
  config.include ActiveSupport::Testing::TimeHelpers
  config.include DatabaseHelpers
  config.include ApiHelpers, type: :request

  # Loading the schema leaves permissions out.
  config.before(:suite) do
    ActiveRecord::Base.connection.execute(Rails.root.join("db/permissions.sql").read)
  end

  config.before do
    Rails.cache.clear
    Campaigns::Running::BUILT.clear
  end
end
