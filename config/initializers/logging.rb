# One line for each request, without the values that it sent.
Rails.application.configure do
  next unless Rails.env.production?

  config.lograge.enabled = true
  config.lograge.formatter = ->(fields) { fields }
  config.lograge.ignore_actions = [ "HealthController#ready" ]
  config.lograge.custom_options = ->(_event) { { store_id: Current.store_id }.compact }
end
