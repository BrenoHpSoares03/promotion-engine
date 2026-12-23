# The numbers that Prometheus collects.
module Metrics
  PORT = 9464
  REGISTRY = Prometheus::Client.registry

  REQUESTS = REGISTRY.histogram(
    :http_request_duration_seconds, docstring: "Time to answer a request", labels: %i[route status],
    buckets: [ 0.005, 0.01, 0.025, 0.05, 0.1, 0.2, 0.5, 1, 2, 5 ]
  )
  PROBLEMS = REGISTRY.counter(:api_problems_total, docstring: "Requests refused, by reason", labels: %i[code])
  ESTIMATES = REGISTRY.counter(:quote_estimates_total, docstring: "Quotes given while the database was down")

  # On a port of its own, which is never published, because these numbers are not for customers.
  def self.serve(registry = REGISTRY)
    app = Prometheus::Middleware::Exporter.new(->(_env) { [ 404, {}, [] ] }, registry:)
    server = Puma::Server.new(app, nil, min_threads: 1, max_threads: 1)
    server.add_tcp_listener("0.0.0.0", PORT)
    server.run
    server
  end
end
