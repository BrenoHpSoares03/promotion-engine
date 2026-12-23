ENV["RAILS_ENV"] = "test"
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
  config.include DatabaseHelpers, type: :database
  config.define_derived_metadata(file_path: %r{/spec/database/}) { |metadata| metadata[:type] = :database }

  # Loading the schema leaves permissions out.
  config.before(:suite) do
    ActiveRecord::Base.connection.execute(Rails.root.join("db/permissions.sql").read)
  end
end
