module Campaigns
  # Many single-use coupons with random codes.
  class CouponBatch < ActiveRecord::Base
    SLICE = 5_000
    # Without the letters and digits that people confuse. Twelve of them cannot be guessed by trying.
    ALPHABET = [ *"A".."Z", *"2".."9" ].without("I", "L", "O").freeze

    has_many :coupons, foreign_key: :batch_id

    scope :unfinished, -> { where("created < quantity") }

    # Returns false if the queue is down or full. The batch is in the database, so it only starts later.
    def self.enqueue(id)
      CreateCouponsJob.perform_async(id)
      true
    rescue RedisClient::Error => error
      logger.warn("coupon batch #{id} waits for the queue: #{error.class}")
      false
    end

    # Queues again the batches that stopped, for example because the queue lost the job.
    def self.resume_stopped(after: 1.minute)
      stopped = unfinished.where(updated_at: ..after.ago).order(:updated_at).limit(100).pluck(:id)
      where(id: stopped).update_all(updated_at: Time.current)
      stopped.take_while { enqueue(it) }.size
    end

    # The coupons and the position are written together, so a job that starts again never repeats or skips a slice.
    # The lock makes a second job for the same batch wait and then continue from the new position.
    def create_slice!
      with_lock do
        size = [ quantity - created, SLICE ].min
        next 0 if size.zero?

        copy(Array.new(size) { new_code })
        update!(created: created + size)
        size
      end
    end

    private

    def new_code = Array.new(12) { ALPHABET.sample(random: SecureRandom) }.join

    def copy(codes)
      raw = self.class.connection.raw_connection
      raw.copy_data("COPY coupons (store_id, campaign_id, batch_id, single_use, code) FROM STDIN") do
        raw.put_copy_data(codes.map { "#{store_id}\t#{campaign_id}\t#{id}\tt\t#{it}\n" }.join)
      end
    end
  end
end
