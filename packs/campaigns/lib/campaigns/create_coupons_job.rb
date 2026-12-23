module Campaigns
  # Sidekiq stops an iterable job between two slices when it shuts down, and starts it again later. The position is in
  # the database and not in the job, so it is right even if the job is lost or runs twice.
  class CreateCouponsJob
    include Sidekiq::IterableJob

    sidekiq_options retry: 5

    def build_enumerator(batch_id, **)
      batch = CouponBatch.find(batch_id)
      left = (batch.quantity - batch.created).fdiv(CouponBatch::SLICE).ceil
      array_enumerator(Array.new(left, &:itself), cursor: nil)
    end

    def each_iteration(_slice, batch_id) = CouponBatch.find(batch_id).create_slice!
  end
end
