require "rails_helper"

RSpec.describe Reporting::CampaignStats, type: :request do
  let(:campaign_id) { running_campaign(limits: { uses: 10 }) }

  # What Kafka would deliver.
  def events = Events::Outbox.order(:id).map { Reporting::Event.parse(it.to_message[:payload]) }
  def totals = get_json("/v1/campaigns/#{campaign_id}/stats")[:totals]

  before do
    campaign_id
    ids = Array.new(4) { reserve(cart, total: 8000)[:id] }
    post_json("/v1/redemptions/#{ids[0]}/confirm")
    post_json("/v1/redemptions/#{ids[1]}/confirm")
    post_json("/v1/redemptions/#{ids[2]}/release")
    travel(11.minutes) { Redemptions::Expire.batch }
  end

  let(:expected) { { reserved: 4, confirmed: 2, released: 1, expired: 1, discount: 4000 } }

  it "counts each event once, in any order and however many times it arrives" do
    all = events
    described_class.count(all.reverse)
    described_class.count(all.first(3) + all.first(3))
    described_class.count([])

    expect(totals).to eq(expected)
  end

  it "counts once when two consumers get the same events", :committed do
    all = events
    Array.new(4) { in_another_connection { described_class.count(all.shuffle) } }.each(&:value)

    expect(totals).to eq(expected)
  end

  it "shows each minute of the last day" do
    described_class.count(events)
    minutes = get_json("/v1/campaigns/#{campaign_id}/stats")[:minutes]

    expect(minutes.sum { it[:reserved] }).to eq(4)
    travel(2.days) { expect(get_json("/v1/campaigns/#{campaign_id}/stats")).to include(minutes: [], totals: expected) }
  end

  it "forgets old events, but not the totals" do
    described_class.count(events)

    expect(described_class.forget_old_events).to eq(0)
    Events::Outbox.update_all(published_at: Time.current)
    travel(31.days) do
      expect(described_class.forget_old_events).to eq(events.size)
      expect(Events::Outbox.delete_old).to be_positive
    end
    expect(totals).to eq(expected)
  end

  it "cannot read what is not an event of a version it knows" do
    valid = { version: 1, id: SecureRandom.uuid, kind: "redemption.reserved", occurred_at: Time.now.iso8601,
              data: { uses: [ { campaign_id: SecureRandom.uuid, discount: 1 } ] } }
    expect(Reporting::Event.parse(valid.to_json)).to be_present
    [ { id: "a" }, { id: 7 }, { data: { uses: [ { campaign_id: "a", discount: 1 } ] } },
      { data: { uses: [ { campaign_id: SecureRandom.uuid, discount: "1" } ] } } ].each do |wrong|
      expect(Reporting::Event.parse(valid.merge(wrong).to_json)).to be_nil
    end
    [ "", "[]", "7", "{}", { version: 2 }.to_json, { version: 1, id: "a" }.to_json,
      { version: 1, id: "a", kind: "redemption.reserved", occurred_at: "now", data: {} }.to_json,
      { version: 1, id: "a", kind: "redemption.reserved", occurred_at: Time.now.iso8601, data: { uses: [ {} ] } }.to_json
    ].each { expect(Reporting::Event.parse(it)).to be_nil }
  end
end
