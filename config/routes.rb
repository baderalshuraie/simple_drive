Rails.application.routes.draw do
  namespace :v1 do
    post "blobs", to: "blobs#create"

    # Ids may contain slashes ("photos/2023/cat.png"), so the id is a glob
    # (*id) that captures the rest of the path. format: false stops Rails from
    # treating ".png" as a response format and cutting it off the id.
    get "blobs/*id", to: "blobs#show", as: :blob, format: false
  end

  # Rails' default /up health check is intentionally not mounted: the brief
  # requires every request to be authenticated.
end
