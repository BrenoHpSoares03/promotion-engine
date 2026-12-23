module Reporting
  # Kafka only hears that a batch was read after it is saved, so nothing is lost if this stops in the middle. An event
  # that cannot be read goes to another topic, because trying it again would stop all the ones behind it.
  class EventsConsumer < Karafka::BaseConsumer
    def consume
      events, unreadable = messages.map { [ it, Event.parse(it.raw_payload) ] }.partition(&:last)
      unreadable.each { |message, _| bury(message) }
      CampaignStats.count(events.map(&:last))
    end

    private

    def bury(message)
      Karafka.logger.error("unreadable event at #{message.partition}/#{message.offset}")
      Karafka.producer.produce_sync(
        topic: Events::DEAD_TOPIC, key: message.key, payload: message.raw_payload,
        headers: { "source" => "#{message.topic}/#{message.partition}/#{message.offset}" }
      )
    end
  end
end
