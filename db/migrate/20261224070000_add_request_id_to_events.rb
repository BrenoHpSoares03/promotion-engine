class AddRequestIdToEvents < ActiveRecord::Migration[8.1]
  # Follows a request from the log of the API to the event that it caused.
  def change = add_column(:outbox_events, :request_id, :text)
end
