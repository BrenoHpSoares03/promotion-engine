class KarafkaApp < Karafka::App
  setup do |config|
    config.kafka = {
      "security.protocol": ENV["KAFKA_TLS"] == "true" ? "ssl" : "plaintext",
      "bootstrap.servers": ENV.fetch("KAFKA_BROKERS", "127.0.0.1:9092"),
      # A new report starts from the first event.
      "auto.offset.reset": "earliest",
      # An event counts as sent when every replica in sync has it.
      acks: "all",
      "message.timeout.ms": 5_000
    }
    config.client_id = "promotion-engine"
    config.group_id = "#{Events::TOPIC}-reporting"
    config.concurrency = 2
    config.pause.timeout = 1_000
    config.pause.max_timeout = 10_000
    config.pause.with_exponential_backoff = true
    config.consumer_persistence = !Rails.env.development?
  end

  Karafka.monitor.subscribe(Karafka::Instrumentation::LoggerListener.new(log_polling: false))

  routes.draw do
    copies = ENV.fetch("KAFKA_REPLICATION", 1).to_i

    topic Events::TOPIC do
      config(partitions: 3, replication_factor: copies, "retention.ms": 7.days.in_milliseconds)
      consumer Reporting::EventsConsumer
    end

    topic Events::DEAD_TOPIC do
      config(partitions: 1, replication_factor: copies, "retention.ms": 30.days.in_milliseconds)
      active false
    end
  end
end
