require "rails_helper"

RSpec.describe StaleCache do
  subject(:cache) { described_class.new("test", fresh_for: 5.seconds) }

  def fetch(value) = cache.fetch("id") { value }.value

  it "loads once while the value is fresh" do
    expect([ fetch(1), fetch(2) ]).to eq([ 1, 1 ])
  end

  it "lets one caller load an old value again, and gives the old one to the others" do
    fetch(1)

    travel(6.seconds) do
      others = nil
      refreshed = cache.fetch("id") do
        others = Array.new(20) { Thread.new { fetch(:loaded_twice) } }.map(&:value)
        2
      end

      expect(others).to eq([ 1 ] * 20)
      expect(refreshed.value).to eq(2)
      expect(fetch(3)).to eq(2)
    end
  end

  it "gives an old value as an estimate while the database is down" do
    fetch(1)

    travel(11.seconds) do
      2.times do
        entry = cache.fetch("id") { raise ActiveRecord::ConnectionNotEstablished }
        expect(entry.to_h).to eq(value: 1, estimate: true)
      end
    end
  end

  it "does not hide other errors, or keep a nil" do
    expect { cache.fetch("id") { raise KeyError } }.to raise_error(KeyError)
    expect([ fetch(nil), fetch(1) ]).to eq([ nil, 1 ])
  end

  it "forgets a value that no longer exists" do
    fetch(1)
    travel(6.seconds) do
      expect(fetch(nil)).to be_nil
      expect(cache.fetch("id") { nil }.value).to be_nil
      expect(Rails.cache.read("test:id")).to be_nil
    end
  end
end
