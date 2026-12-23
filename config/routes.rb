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
      resources :coupon_batches, only: :create
      resource :stats, only: :show
    end
    resources :coupon_batches, only: :show do
      get :coupons, on: :member
    end
    resources :quotes, only: :create
    resources :redemptions, only: %i[show create] do
      member do
        post :confirm
        post :release
      end
    end
  end
end
