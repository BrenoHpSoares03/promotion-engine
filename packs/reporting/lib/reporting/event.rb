module Reporting
  # What the reports need from an event. Fields that they do not know are ignored, so new ones can be added.
  Event = Data.define(:id, :kind, :occurred_at, :uses) do
    # Returns nil for anything that is not an event of a version that this code knows. PostgreSQL would refuse a value of
    # the wrong type, and then the consumer would try the same event forever.
    def self.parse(payload)
      event = JSON.parse(payload)
      return unless event["version"] == Events::VERSION

      new(id: uuid(event.fetch("id")), kind: event.fetch("kind"), occurred_at: Time.iso8601(event.fetch("occurred_at")),
          uses: event.fetch("data").fetch("uses", []).map { [ uuid(it.fetch("campaign_id")), amount(it.fetch("discount")) ] })
    rescue JSON::ParserError, KeyError, ArgumentError, TypeError, NoMethodError
      nil
    end

    def self.uuid(value) = value.match?(/\A\h{8}(-\h{4}){3}-\h{12}\z/) ? value : raise(ArgumentError, "not a UUID")
    def self.amount(value) = value.is_a?(Integer) && value.between?(0, 10**15) ? value : raise(ArgumentError, "not an amount")
    private_class_method :uuid, :amount
  end
end
