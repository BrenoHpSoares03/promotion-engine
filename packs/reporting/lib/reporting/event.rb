module Reporting
  # What the reports need from an event. Fields that they do not know are ignored, so new ones can be added.
  Event = Data.define(:id, :kind, :occurred_at, :uses) do
    # Returns nil for anything that is not an event of a version that this code knows.
    def self.parse(payload)
      event = JSON.parse(payload)
      return unless event["version"] == Events::VERSION

      new(id: event.fetch("id"), kind: event.fetch("kind"), occurred_at: Time.iso8601(event.fetch("occurred_at")),
          uses: event.fetch("data").fetch("uses", []).map { it.fetch_values("campaign_id", "discount") })
    rescue JSON::ParserError, KeyError, ArgumentError, TypeError, NoMethodError
      nil
    end
  end
end
