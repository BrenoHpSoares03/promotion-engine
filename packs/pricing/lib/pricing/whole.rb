module Pricing
  module Whole
    # Refuses a float before it gets into a price.
    def self.check!(at_least:, at_most: nil, **named)
      named.each do |name, value|
        next if value.is_a?(Integer) && (at_least..at_most).cover?(value)
        raise ArgumentError, "#{name} must be a whole number, #{at_least} or more#{" and up to #{at_most}" if at_most}"
      end
    end
  end
end
