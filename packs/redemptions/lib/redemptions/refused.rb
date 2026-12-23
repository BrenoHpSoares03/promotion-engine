module Redemptions
  # A reservation or a change that the rules do not allow. The code is part of the API.
  class Refused < StandardError
    attr_reader :code, :details

    def initialize(code, message, **details)
      @code = code
      @details = details
      super(message)
    end
  end
end
