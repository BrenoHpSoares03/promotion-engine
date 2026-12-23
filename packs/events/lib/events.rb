# Tells other systems what happened, through Kafka.
module Events
  TOPIC = ENV.fetch("EVENTS_TOPIC", "promotion-events")
  # Events that nobody could read, for a person to look at.
  DEAD_TOPIC = "#{TOPIC}-dead"
  VERSION = 1
end
