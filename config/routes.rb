Rails.application.routes.draw do
  mount ActionCable.server => "/cable"

  root "home#index"

  scope "/admin" do
    get "/", to: "dashboard#index", as: :admin_root

    get "login", to: "sessions#new", as: :login
    post "login", to: "sessions#create"
    delete "session", to: "sessions#destroy"

    resources :users, only: %i[index create update destroy]
    resources :roles, only: %i[index create update destroy] do
      collection do
        post :bulk
        get :audit_logs
        get :export
      end
    end
    resources :permissions, only: %i[index create update destroy] do
      collection do
        post :bulk
        get :audit_logs
        get :export
      end
    end
    resources :api_endpoints, only: %i[index create update destroy], path: "api-endpoints" do
      collection do
        post :bulk
        get :audit_logs
        get :export
      end
    end
    patch "notifications/mark-all-read", to: "notifications#mark_all_read"
  end

  namespace :api do
    namespace :v1 do
      get "health", to: "health#show"
      resources :users, only: %i[index]
    end
  end

  match "/400", to: "errors#show", via: :all, defaults: { code: 400 }
  match "/401", to: "errors#show", via: :all, defaults: { code: 401 }
  match "/403", to: "errors#show", via: :all, defaults: { code: 403 }
  match "/404", to: "errors#show", via: :all, defaults: { code: 404 }
  match "/422", to: "errors#show", via: :all, defaults: { code: 422 }
  match "/500", to: "errors#show", via: :all, defaults: { code: 500 }

  # Redirect to localhost from 127.0.0.1 to use same IP address with Vite server
  constraints(host: "127.0.0.1") do
    get "(*path)", to: redirect { |params, req| "#{req.protocol}localhost:#{req.port}/#{params[:path]}" }
  end
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker
end
