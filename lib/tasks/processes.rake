namespace :processes do
  desc "Expire reservations, start again the coupon batches that stopped and delete old events"
  task maintenance: :environment do
    WorkerLoop.new("maintenance").stop_on_signals.run do
      Redemptions::Expire.batch + Campaigns::CouponBatch.resume_stopped +
        Events::Outbox.delete_old + Reporting::CampaignStats.forget_old_events
    end
  end

  desc "Send the events in the outbox to Kafka"
  task publisher: :environment do
    WorkerLoop.new("publisher", pause: 0.2, retry_on: [ WaterDrop::Errors::ProduceError ]).stop_on_signals.run do
      Events::Outbox.publish_batch
    end
    Karafka.producer.close
  end
end
