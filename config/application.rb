require_relative "boot"

require "rails"
require "active_model/railtie"
require "active_record/railtie"
require "action_controller/railtie"

Bundler.require(*Rails.groups)

module PromotionEngine
  class Application < Rails::Application
    config.load_defaults 8.1
    config.autoload_lib(ignore: %w[tasks])
    config.paths.add "packs", glob: "*/lib", eager_load: true

    # The Ruby format cannot describe triggers.
    config.active_record.schema_format = :sql
    config.generators.orm :active_record, primary_key_type: :uuid
  end
end
