class ApplicationController < ActionController::Base
  allow_browser versions: :modern

  # Single-user app that holds personal health data: everything sits behind
  # HTTP basic auth configured through APP_USERNAME / APP_PASSWORD.
  before_action :authenticate

  private

  def authenticate
    return if Rails.env.test? && !ENV["REQUIRE_AUTH_IN_TEST"]

    authenticate_or_request_with_http_basic("Health Comparison Tool") do |username, password|
      expected_password = ENV["APP_PASSWORD"].to_s
      next false if expected_password.empty?

      ActiveSupport::SecurityUtils.secure_compare(username, ENV.fetch("APP_USERNAME", "admin")) &
        ActiveSupport::SecurityUtils.secure_compare(password, expected_password)
    end
  end
end
