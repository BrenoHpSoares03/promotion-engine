namespace :processes do
  desc "Expire reservations, and start again the coupon batches that stopped"
  task maintenance: :environment do
    WorkerLoop.new("maintenance").stop_on_signals.run do
      Redemptions::Expire.batch + Campaigns::CouponBatch.resume_stopped
    end
  end
end
