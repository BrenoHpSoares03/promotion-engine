require "rails_helper"

RSpec.describe JsonLog do
  def line(message) = JSON.parse(described_class.new.call("INFO", Time.utc(2026, 1, 1), nil, message), symbolize_names: true)

  it "writes one JSON object, with the request" do
    Current.request_id = "abc"

    expect(line("two\nlines")).to eq(time: "2026-01-01T00:00:00.000Z", level: "info", request_id: "abc", message: "two\nlines")
    expect(line({ status: 200 })).to include(status: 200, request_id: "abc")
    expect(line(KeyError.new("lost"))[:message]).to include("lost (KeyError)")
  end
end
