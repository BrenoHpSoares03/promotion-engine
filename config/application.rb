require_relative "boot"

require "rails"
require "active_model/railtie"
require "active_record/railtie"
require "action_controller/railtie"
require "action_view/railtie"

Bundler.require(*Rails.groups)

module PromotionEngine
  class Application < Rails::Application
    config.load_defaults 8.1
    config.autoload_lib(ignore: %w[tasks])
    config.paths.add "packs", glob: "*/lib", eager_load: true

    # The Ruby format cannot describe triggers.
    config.active_record.schema_format = :sql
    config.cache_store = :redis_cache_store, {
      url: ENV.fetch("CACHE_REDIS_URL", "redis://127.0.0.1:6379/0"), namespace: "promotions:#{Rails.env}",
      # The cache is an optimization, so a slow Redis has to be given up quickly.
      connect_timeout: 0.2, read_timeout: 0.2, write_timeout: 0.2, reconnect_attempts: 0,
      # After 3 errors, a connection stops trying for 2 seconds, so a request does not wait for each key.
      circuit_breaker: { error_threshold: 3, error_threshold_timeout: 5, error_timeout: 2 }
    }
    config.generators.orm :active_record, primary_key_type: :uuid
  end
end
