module Events
  class Outbox < ActiveRecord::Base
    self.table_name = "outbox_events"

    KEPT_FOR = 7.days

    scope :waiting, -> { where(published_at: nil) }

    # Has to run in the transaction that makes the change, so that both are saved or neither is.
    def self.add(kind, key:, data:) = insert_all!([ { kind:, key:, data:, request_id: Current.request_id } ], record_timestamps: false)

    # Returns how many went to Kafka. If the process stops between Kafka and the update, the same events go again.
    def self.publish_batch(size: 500, producer: Karafka.producer)
      transaction do
        events = waiting.order(:id).limit(size).lock("FOR UPDATE SKIP LOCKED").to_a
        next 0 if events.empty?

        producer.produce_many_sync(events.map(&:to_message))
        where(id: events.map(&:id)).update_all(published_at: Time.current)
      end
    end

    def self.delete_old(size: 5_000)
      where(id: where(published_at: ..KEPT_FOR.ago).limit(size).select(:id)).delete_all
    end

    def to_message
      { topic: TOPIC, key:, payload: { id:, kind:, version: VERSION, occurred_at: occurred_at.iso8601(6),
                   request_id:, data: }.to_json }
    end
  end
end
