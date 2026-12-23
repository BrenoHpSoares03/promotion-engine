# What belongs to the request being answered.
class Current < ActiveSupport::CurrentAttributes
  attribute :request_id, :store_id
end
