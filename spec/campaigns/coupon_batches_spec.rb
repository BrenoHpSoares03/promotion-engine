require "rails_helper"

RSpec.describe "Coupon batches", type: :request do
  let(:campaign_id) { running_campaign(offers: [ { kind: "percent", percent_bps: 1000 } ]) }
  let(:queued) { [] }

  before do
    stub_const("Campaigns::CouponBatch::SLICE", 40)
    allow(Campaigns::CreateCouponsJob).to receive(:perform_async) { queued << it }
  end

  def create_batch(quantity) = post_json("/v1/campaigns/#{campaign_id}/coupon_batches", { quantity: })

  def work(batch_id)
    job = Campaigns::CreateCouponsJob.new
    job.jid = SecureRandom.hex
    job.perform(batch_id)
  end

  it "creates every coupon in the background" do
    batch = create_batch(100)
    expect(response).to have_http_status(:accepted)
    expect(queued).to eq([ batch[:id] ])

    work(batch[:id])
    expect(get_json("/v1/coupon_batches/#{batch[:id]}")).to include(quantity: 100, created: 100)

    code = get_json("/v1/coupon_batches/#{batch[:id]}/coupons")[:codes].first
    expect(post_json("/v1/quotes", cart(coupon: code, customer_ref: "c1"))).to include(total: 9000)
  end

  it "continues from where it stopped, even if it runs twice" do
    id = create_batch(100)[:id]
    Campaigns::CouponBatch.find(id).create_slice!
    2.times { work(id) }

    expect(Campaigns::Coupon.where(batch_id: id).count).to eq(100)
  end

  it "lists the codes in pages" do
    stub_const("V1::CouponBatchesController::PAGE", 60)
    id = create_batch(100)[:id]
    work(id)

    first = get_json("/v1/coupon_batches/#{id}/coupons")
    second = get_json("/v1/coupon_batches/#{id}/coupons?after=#{first[:next]}")
    expect([ first, second ].map { it[:codes].size }).to eq([ 60, 40 ])
    expect((first[:codes] | second[:codes]).size).to eq(100)
    expect(second[:next]).to be_nil
  end

  it "is queued later if the queue is down or full, or if the job was lost" do
    allow(Campaigns::CreateCouponsJob).to receive(:perform_async).and_raise(RedisClient::CommandError, "OOM")
    id = create_batch(100)[:id]
    expect(response).to have_http_status(:accepted)

    expect(Campaigns::CouponBatch.resume_stopped).to eq(0)
    allow(Campaigns::CreateCouponsJob).to receive(:perform_async).and_raise(RedisClient::CannotConnectError)
    travel(2.minutes) { expect(Campaigns::CouponBatch.resume_stopped).to eq(0) }

    allow(Campaigns::CreateCouponsJob).to receive(:perform_async) { queued << it }
    travel(4.minutes) { 2.times { Campaigns::CouponBatch.resume_stopped } }
    expect(queued).to eq([ id ])
  end

  it "does not repeat a slice when two jobs run together", :committed do
    id = create_batch(200)[:id]
    Array.new(2) { in_another_connection { work(id) } }.each(&:value)

    expect(Campaigns::Coupon.where(batch_id: id).count).to eq(200)
    expect(Campaigns::CouponBatch.find(id).created).to eq(200)
  end
end
