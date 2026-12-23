require "rails_helper"

RSpec.describe "Health", type: :request do
  it "tells that the process is up" do
    get "/health/live"

    expect(response).to have_http_status(:ok)
  end

  it "tells if it can reach the database" do
    get "/health/ready"
    expect(response).to have_http_status(:ok)

    database_down
    allow(ActiveRecord::Base).to receive(:connection).and_raise(ActiveRecord::ConnectionNotEstablished)
    get "/health/ready"
    expect(response).to have_http_status(:service_unavailable)
  end
end
