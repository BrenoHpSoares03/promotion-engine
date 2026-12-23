Rails.application.routes.draw do
  get "health/live" => "rails/health#show"

  namespace :v1 do
    resources :campaigns, only: %i[index show create] do
      member do
        post :publish
        post :retire
      end
      resources :versions, only: :create
      resources :coupons, only: :create
    end
    resources :quotes, only: :create
  end
end
