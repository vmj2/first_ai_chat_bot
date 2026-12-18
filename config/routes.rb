Rails.application.routes.draw do
  devise_for :users

  authenticated :user do
    root to: "tax_chats#show", as: :authenticated_root
  end
  root to: "pages#home"

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  resources :inputs, path: "reportes", only: [:index, :new, :create, :show, :destroy]
  get "/chat", to: "tax_chats#show", as: :tax_chat
  post "/chat/projection", to: "projections#create", as: :chat_projection
  post "/chat", to: "tax_chats#create"
  get "chats/:id", to: "tax_chats#show", as: :saved_tax_chat
  post "chats/:id/report", to: "tax_chats#create_report", as: :tax_chat_report
end
