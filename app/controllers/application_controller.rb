class ApplicationController < ActionController::API
  include ActionController::HttpAuthentication::Token::ControllerMethods

  # Every endpoint requires "Authorization: Bearer <token>".
  before_action :authenticate

  # Request bodies are parsed lazily, the first time params is read. A body
  # that is not valid JSON lands here.
  rescue_from ActionDispatch::Http::Parameters::ParseError do
    render json: { error: "Request body is not valid JSON" }, status: :bad_request
  end

  private

  def authenticate
    authenticate_or_request_with_http_token do |token, _options|
      ApiToken.valid?(token)
    end
  end

  # Called by authenticate_or_request_with_http_token when the token is
  # missing or wrong. Overridden to answer in JSON, like the rest of the API.
  def request_http_token_authentication(realm = "Application", _message = nil)
    headers["WWW-Authenticate"] = %(Bearer realm="#{realm.delete('"')}")
    render json: { error: "Unauthorized" }, status: :unauthorized
  end
end
