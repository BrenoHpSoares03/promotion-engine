require "rails_helper"

# With a real Kafka and the real consumer, in a process of its own.
RSpec.describe "Events through Kafka", :committed, type: :request do
  def karafka(*command) = spawn("bundle", "exec", "karafka", *command, out: Rails.root.join("log/karafka-test.log").to_s, err: %i[child out])

  before(:context) { Process.wait(karafka("topics", "migrate")) }

  it "arrive in the report once, even if sent twice, and an unreadable one stops nothing" do
    id = running_campaign
    redemption_id = reserve(cart, total: 8000)[:id]
    post_json("/v1/redemptions/#{redemption_id}/confirm")

    marker = "unreadable #{SecureRandom.hex}"
    Karafka.producer.produce_sync(topic: Events::TOPIC, key: redemption_id, payload: marker)
    expect(Events::Outbox.publish_batch).to eq(3)
    expect(Events::Outbox.publish_batch).to eq(0)
    Events::Outbox.update_all(published_at: nil)
    Events::Outbox.publish_batch

    consumer = karafka("server")
    begin
      Timeout.timeout(40) { sleep 0.2 until get_json("/v1/campaigns/#{id}/stats")[:totals][:confirmed] == 1 }
    ensure
      Process.kill("TERM", consumer)
      Process.wait(consumer)
    end

    expect(get_json("/v1/campaigns/#{id}/stats")[:totals]).to include(reserved: 1, confirmed: 1, discount: 2000)
    expect(Karafka::Admin.read_topic(Events::DEAD_TOPIC, 0, 10).map(&:raw_payload)).to include(marker)
  end

  it "wait in the outbox while Kafka is down" do
    running_campaign
    down = WaterDrop::Producer.new do |config|
      config.kafka = { "bootstrap.servers": "127.0.0.1:1", "message.timeout.ms": 200 }
      config.logger = Logger.new(nil)
    end

    expect { Events::Outbox.publish_batch(producer: down) }.to raise_error(WaterDrop::Errors::ProduceError)
    expect(Events::Outbox.waiting.count).to eq(1)
    down.close!
  end

  it "are not written when the change is undone" do
    running_campaign(limits: { uses: 1 })
    reserve(cart, total: 8000)
    expect { reserve(cart, total: 8000, customer: "c2") }.not_to change(Events::Outbox, :count)
  end
end
