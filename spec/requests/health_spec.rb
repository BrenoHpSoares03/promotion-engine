require "rails_helper"

RSpec.describe "Health", type: :request do
  it "tells that the process is up" do
    get "/health/live"

    expect(response).to have_http_status(:ok)
  end
end
