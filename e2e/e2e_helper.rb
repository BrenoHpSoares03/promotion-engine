# Drives the containers of compose.yaml from outside, like a store would. It never loads the application.
require "json"
require "net/http"
require "open3"
require "securerandom"
require "time"

module Containers
  def compose(*command)
    output, status = Open3.capture2e("docker", "compose", *command)
    raise "docker compose #{command.join(" ")} failed:\n#{output}" unless status.success?

    output
  end

  def sql(statement) = compose("exec", "-T", "postgres", "psql", "-U", "promotion", "-d", "promotion_engine", "-Atc", statement).strip

  def without(*services)
    compose("stop", "--timeout", "3", *services)
    yield
  ensure
    compose("up", "--detach", "--wait", "--no-build", *services)
  end
end

module Client
  Answer = Data.define(:status, :body) do
    def [](key) = body[key]
  end

  API = URI(ENV.fetch("API_URL", "http://127.0.0.1:3000"))

  # A new store for each run, so that they do not share campaigns.
  def self.key
    @key ||= ENV["STORE_KEY"] || Class.new { extend Containers }
                  .compose("run", "--rm", "--no-deps", "migrate", "bundle", "exec", "rails", "stores:create[E2E]")[/pe_\S+/]
  end

  def call(method, path, body = nil, headers = {})
    request = Net::HTTP.const_get(method.capitalize).new(path, { "Authorization" => "Bearer #{Client.key}", "Content-Type" => "application/json", **headers })
    request.body = body.to_json if body
    response = Net::HTTP.start(API.host, API.port, read_timeout: 20) { it.request(request) }
    Answer.new(status: response.code.to_i, body: JSON.parse(response.body, symbolize_names: true))
  end

  # Each test uses a product of its own.
  def sku = @sku ||= "sku-#{SecureRandom.hex(6)}"

  def campaign(**attributes)
    offers = [ { kind: "flash_price", sku:, price: 15_000 } ]
    version = { starts_at: (Time.now - 60).iso8601, ends_at: (Time.now + 3600).iso8601, offers: }
    id = call(:post, "/v1/campaigns", { name: "Flash", currency: "USD", version:, **attributes })[:id]
    call(:post, "/v1/campaigns/#{id}/publish", { version: 1 })
    id
  end

  def cart = { currency: "USD", lines: [ { sku:, unit_price: 20_000, quantity: 1 } ] }
  def quote = call(:post, "/v1/quotes", cart)

  def reserve(key: SecureRandom.uuid, customer: SecureRandom.uuid)
    call(:post, "/v1/redemptions", cart.merge(customer_ref: customer, total: 15_000), "Idempotency-Key" => key)
  end

  def units(campaign_id)
    call(:get, "/v1/campaigns/#{campaign_id}")[:limits].find { it[:kind] == "units" }.values_at(:reserved, :confirmed)
  end

  def totals(campaign_id) = call(:get, "/v1/campaigns/#{campaign_id}/stats")[:totals]

  def eventually(within: 30)
    deadline = Time.now + within
    begin
      yield
    rescue RSpec::Expectations::ExpectationNotMetError
      raise if Time.now > deadline

      sleep 0.3
      retry
    end
  end

  def in_parallel(threads, times)
    work = Queue.new
    times.times { work << it }
    work.close
    Array.new(threads) do
      Thread.new do
        answers = []
        while (index = work.pop)
          answers << yield(index)
        end
        answers
      end
    end.flat_map(&:value)
  end

  # The counters of every campaign have to match the reservations behind them.
  def expect_counters_to_match
    wrong = sql(<<~SQL)
      SELECT count(*) FROM (
        SELECT limits.id FROM limits
        LEFT JOIN limit_usages ON limit_usages.limit_id = limits.id
        LEFT JOIN redemptions ON redemptions.id = limit_usages.redemption_id
        WHERE strategy = 'counter'
        GROUP BY limits.id
        HAVING reserved <> coalesce(sum(amount) FILTER (WHERE redemptions.status = 'reserved'), 0)
            OR confirmed <> coalesce(sum(amount) FILTER (WHERE redemptions.status = 'confirmed'), 0)
        UNION ALL
        SELECT limit_id FROM limit_units LEFT JOIN redemptions ON redemptions.id = redemption_id
        WHERE state <> coalesce(redemptions.status, 'free')
      ) AS wrong
    SQL
    expect(wrong).to eq("0")
  end
end

RSpec.configure do |config|
  config.disable_monkey_patching!
  config.include Containers
  config.include Client
end
