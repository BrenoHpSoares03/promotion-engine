require "prometheus/client/data_stores/direct_file_store"
require "prometheus/middleware/exporter"
require "puma/server"

# The API has several processes, and each one writes its numbers to files that are added together.
if ENV["METRICS_DIR"]
  Prometheus::Client.config.data_store = Prometheus::Client::DataStores::DirectFileStore.new(dir: ENV["METRICS_DIR"])
end

ActiveSupport::Notifications.subscribe("process_action.action_controller") do |event|
  next if event.payload[:controller] == "HealthController"

  route = "#{event.payload[:controller].delete_suffix("Controller").underscore}##{event.payload[:action]}"
  Metrics::REQUESTS.observe(event.duration / 1000, labels: { route:, status: event.payload[:status] || 500 })
end
