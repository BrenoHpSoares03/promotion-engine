require_relative "e2e_helper"
require "capybara/cuprite"
require "capybara/rspec"

Capybara.register_driver(:chrome) do |app|
  # Chrome's own sandbox is not available in most containers.
  Capybara::Cuprite::Driver.new(app, browser_path: ENV["CHROME_PATH"], browser_options: { "no-sandbox": nil }, process_timeout: 20)
end
Capybara.run_server = false
Capybara.enable_aria_label = true
Capybara.app_host = Client::API.to_s
Capybara.default_max_wait_time = 10

RSpec.describe "The screen", type: :feature do
  before do
    Capybara.current_driver = :chrome
    page.driver.current_page.headers.set("Authorization" => "Basic #{[ "admin:admin" ].pack("m0")}")
  end

  it "creates and publishes a campaign, and shows a reservation without reloading" do
    Client.key
    visit "/admin/campaigns/new"
    fill_in "Name", with: "Sneakers #{sku}"
    all("#campaign_store_id option").last.select_option
    select "Flash price", from: "Kind"
    expect(page).to have_no_field("Percentage")
    fill_in "Price of each unit", with: "150.00"
    fill_in "Product code", with: sku
    fill_in "Units of the product", with: "5"
    click_button "Create draft"
    click_button "Publish"
    expect(page).to have_text("Published.")
    expect(page).to have_text("5 left of 5")

    # The newest store is the one that this key belongs to.
    expect(reserve.status).to eq(201)
    expect(page).to have_text("4 left of 5")
  end

  it "explains the price of a cart" do
    campaign
    visit "/admin/simulation"
    all("#simulation_store_id option").last.select_option
    fill_in "Product code, line 1", with: sku
    fill_in "Price, line 1", with: "200"
    fill_in "Quantity, line 1", with: "2"
    click_button "Calculate"

    expect(page).to have_text("Total USD 300.00", normalize_ws: true)
  end
end
