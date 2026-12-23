Rails.application.routes.draw do
  get "health/live" => "rails/health#show"
  get "health/ready" => "health#ready"

  root to: redirect("/admin/campaigns")

  namespace :admin do
    resources :campaigns, only: %i[index show new create] do
      member do
        get :live
        post :publish
        post :retire
      end
    end
    resource :simulation, only: :show
  end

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
