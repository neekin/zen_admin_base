Rails.application.routes.draw do
  Admin::ResourceRegistry.load_default!
  Api::ResourceRegistry.load_default!

  mount ActionCable.server => "/cable"

  root "home#index"
  get "/docs", to: "guides#index", as: :guides

  scope "/admin" do
    get "/", to: "dashboard#index", as: :admin_root

    get "login", to: "sessions#new", as: :login
    post "login", to: "sessions#create"
    delete "session", to: "sessions#destroy"

    resources :users, only: %i[index create update destroy]

    Admin::ResourceRegistry.all.each do |entry|
      defaults admin_resource_key: entry.route_key do
        resources entry.route_key.to_sym, only: %i[index create update destroy], controller: "admin_resources", path: entry.path do
          member do
            post :restore
            delete :purge
          end

          collection do
            post :bulk
            get :audit_logs
            get :export
            post :import
            get "relation-options/:field", action: :relation_options, as: :relation_options
            post "audit-logs/:audit_log_id/restore", action: :restore_audit_log, as: :restore_audit_log
          end
        end
      end
    end

    patch "notifications/mark-all-read", to: "notifications#mark_all_read"
  end

  namespace :api do
    get "docs", to: "docs#swagger", as: :docs
    get "docs/openapi.json", to: "docs#openapi", as: :docs_openapi

    namespace :v1 do
      get "health", to: "health#show"
      post "auth/login", to: "auth#create", as: :auth_login
      post "auth/refresh", to: "auth#refresh", as: :auth_refresh
      delete "auth/logout", to: "auth#destroy", as: :auth_logout
      get "auth/me", to: "auth#show", as: :auth_me

      Api::ResourceRegistry.for_version(:v1).each do |entry|
        defaults api_version: "v1", api_resource_key: entry.route_key do
          resources entry.route_key.to_sym, only: entry.only, controller: "/api/resources", path: entry.path
        end
      end
    end

    match "*path", to: "errors#not_found", via: :all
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
