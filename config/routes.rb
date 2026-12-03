require "sidekiq/web"
require "sidekiq/cron/web"

Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check

  root "dashboard#show"

  # Per-metric comparison across sources, e.g. /compare/resting_heart_rate
  get "compare/:metric" => "comparisons#show", as: :comparison

  # Settings: data sources, connection status, sync buttons
  resources :connections, only: :index

  # WHOOP OAuth + sync
  namespace :whoop do
    get "connect" => "connections#new", as: :connect
    get "callback" => "connections#create", as: :callback
    delete "disconnect" => "connections#destroy", as: :disconnect
    post "sync" => "syncs#create", as: :sync
  end

  # Google Health API (Fitbit) OAuth + sync
  namespace :google_health do
    get "connect" => "connections#new", as: :connect
    get "callback" => "connections#create", as: :callback
    delete "disconnect" => "connections#destroy", as: :disconnect
    post "sync" => "syncs#create", as: :sync
  end

  # Apple Health export.xml / export.zip uploads and import history
  resources :imports, only: %i[index new create show]

  mount Sidekiq::Web => "/sidekiq"
end
