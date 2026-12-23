require_relative "e2e_helper"

# Stops real containers in the middle of the work.
RSpec.describe "When something fails" do
  it "Kafka: purchases go on, and the events arrive later" do
    id = campaign(limits: { units: [ { sku:, max: 100 } ] })
    without("kafka") do
      expect(in_parallel(5, 20) { reserve.status }).to all(eq(201))
      expect(totals(id)[:reserved]).to eq(0)
    end

    eventually(within: 60) { expect(totals(id)[:reserved]).to eq(20) }
  end

  it "the cache: quotes and reservations go on" do
    campaign
    without("cache") do
      expect(quote.body).to include(total: 15_000, estimate: false)
      expect(reserve.status).to eq(201)
    end
  end

  it "PostgreSQL: quotes become estimates, and a reservation can be repeated later" do
    campaign
    # Long enough for every process to notice that Redis is back, after the test before this one.
    4.times do
      quote
      sleep 1
    end
    key = SecureRandom.uuid
    without("postgres") do
      eventually { expect(quote.body).to include(total: 15_000, estimate: true) }
      expect(reserve(key:, customer: "c1").status).to eq(503)
    end

    eventually { expect(reserve(key:, customer: "c1").status).to eq(201) }
    expect(reserve(key:, customer: "c1").status).to eq(200)
  end

  it "the API: no reservation is half done" do
    id = campaign(limits: { units: [ { sku:, max: 1000 } ] })
    keys = Array.new(300) { SecureRandom.uuid }
    killer = Thread.new do
      sleep 0.7
      compose("kill", "--signal", "KILL", "api")
    end
    answers = in_parallel(10, keys.size) do |index|
      reserve(key: keys[index], customer: "c#{index}").status
    rescue SystemCallError, EOFError, Net::ReadTimeout
      :no_answer
    end
    killer.join
    expect(answers).to include(201, :no_answer)

    # A store that got no answer asks again with the same key.
    compose("up", "--detach", "--wait", "--no-build", "api")
    in_parallel(10, keys.size) { |index| reserve(key: keys[index], customer: "c#{index}") }
    expect(units(id).sum + sql("SELECT count(*) FROM redemptions WHERE status = 'expired' AND idempotency_key IN ('#{keys.join("','")}')").to_i).to eq(300)
    expect_counters_to_match
  end

  it "the background processes: the work continues when they come back" do
    id = campaign(limits: { units: [ { sku:, max: 1000 } ] })
    in_parallel(10, 200) { reserve }
    compose("kill", "--signal", "KILL", "publisher", "reporter", "maintenance")
    in_parallel(10, 100) { reserve }
    compose("up", "--detach", "--wait", "--no-build", "publisher", "reporter", "maintenance")

    eventually(within: 60) { expect(totals(id)).to include(reserved: 300, expired: 300) }
    expect(units(id)).to eq([ 0, 0 ])
    expect_counters_to_match
  end

  it "a wrong limit: an alarm rings until it is repaired" do
    id = campaign(limits: { units: [ { sku:, max: 10 } ] })
    eventually(within: 90) { expect(ringing).to be_empty }

    sql("UPDATE limits SET reserved = 3 WHERE campaign_id = '#{id}'")
    eventually(within: 60) { expect(ringing).to eq([ "wrong-limits" ]) }
    sql("UPDATE limits SET reserved = 0 WHERE campaign_id = '#{id}'")
    eventually(within: 90) { expect(ringing).to be_empty }
  end

  def ringing
    groups = JSON.parse(Net::HTTP.get(URI("http://127.0.0.1:3001/api/prometheus/grafana/api/v1/rules"))).dig("data", "groups")
    rules = groups.flat_map { it["rules"] }
    expect(rules.size).to eq(7)
    # The budgets of other tests may be almost gone.
    rules.reject { it["state"] == "inactive" }.map { it["uid"] } - [ "budget-ending" ]
  end
end
