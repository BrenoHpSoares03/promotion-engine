Rails.application.routes.draw do
  get "health/live" => "rails/health#show"
end
