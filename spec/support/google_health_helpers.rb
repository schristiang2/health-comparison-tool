# WebMock helpers and fixtures for the Google Health API specs.
module GoogleHealthHelpers
  API_ROOT = "https://health.googleapis.com/v4/users/me".freeze
  TOKEN_URL = "https://oauth2.googleapis.com/token".freeze
  REVOKE_URL = "https://oauth2.googleapis.com/revoke".freeze
  JSON_HEADERS = { "Content-Type" => "application/json; charset=UTF-8" }.freeze

  def google_health_fixture(name)
    Rails.root.join("spec/fixtures/files/google_health/#{name}.json").read
  end

  def google_health_response(name, status: 200, headers: {})
    { status:, body: google_health_fixture(name), headers: JSON_HEADERS.merge(headers) }
  end

  def google_health_reconcile_url(data_type)
    %r{\A#{Regexp.escape("#{API_ROOT}/dataTypes/#{data_type}/dataPoints:reconcile")}(\?|\z)}
  end

  def google_health_daily_roll_up_url(data_type)
    "#{API_ROOT}/dataTypes/#{data_type}/dataPoints:dailyRollUp"
  end

  def stub_google_health_reconcile(data_type, *fixtures)
    stub_request(:get, google_health_reconcile_url(data_type))
      .to_return(*fixtures.map { |fixture| google_health_response(fixture) })
  end

  def stub_google_health_daily_roll_up(data_type, fixture)
    stub_request(:post, google_health_daily_roll_up_url(data_type))
      .to_return(google_health_response(fixture))
  end

  def stub_google_health_identity(fixture = "identity", status: 200)
    stub_request(:get, "#{API_ROOT}/identity").to_return(google_health_response(fixture, status:))
  end

  def stub_google_token(fixture, status: 200)
    stub_request(:post, TOKEN_URL).to_return(google_health_response(fixture, status:))
  end

  def create_google_health_connection(**attributes)
    Connection.create!(
      provider: "google_health",
      access_token: "stored-access-token",
      refresh_token: "stored-refresh-token",
      expires_at: 1.hour.from_now,
      scopes: GoogleHealth::Scopes::REQUESTED.join(" "),
      external_user_id: "4815162342-health-user",
      **attributes
    )
  end

  def google_health_oauth
    GoogleHealth::OAuth.new(client_id: "test-client-id", client_secret: "test-client-secret",
                            redirect_uri: "http://localhost:3000/google_health/callback")
  end

  # Sets the OAuth client env vars for the duration of the block.
  def with_google_health_credentials(client_id: "test-client-id", client_secret: "test-client-secret")
    previous = ENV.to_h.slice("GOOGLE_HEALTH_CLIENT_ID", "GOOGLE_HEALTH_CLIENT_SECRET")
    ENV["GOOGLE_HEALTH_CLIENT_ID"] = client_id
    ENV["GOOGLE_HEALTH_CLIENT_SECRET"] = client_secret
    yield
  ensure
    %w[GOOGLE_HEALTH_CLIENT_ID GOOGLE_HEALTH_CLIENT_SECRET].each { |key| ENV[key] = previous[key] }
  end
end

RSpec.configure do |config|
  config.include GoogleHealthHelpers
end
