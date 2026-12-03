require "rails_helper"

RSpec.describe GoogleHealth::OAuth do
  subject(:oauth) { google_health_oauth }

  describe "#authorize_url" do
    it "asks Google for offline access to the read-only Google Health scopes" do
      uri = URI(oauth.authorize_url(state: "state-123"))
      query = Rack::Utils.parse_query(uri.query)

      expect("#{uri.scheme}://#{uri.host}#{uri.path}").to eq("https://accounts.google.com/o/oauth2/v2/auth")
      expect(query).to include(
        "client_id" => "test-client-id",
        "redirect_uri" => "http://localhost:3000/google_health/callback",
        "response_type" => "code",
        "access_type" => "offline",
        "prompt" => "consent",
        "include_granted_scopes" => "true",
        "state" => "state-123"
      )
      expect(query["scope"].split).to match_array(GoogleHealth::Scopes::REQUESTED)
    end
  end

  describe ".redirect_uri" do
    it "builds the callback from the app's base URL" do
      expect(described_class.redirect_uri).to eq("#{Rails.configuration.x.app_base_url}/google_health/callback")
    end
  end

  describe "#configured?" do
    it "requires both the client id and secret" do
      expect(oauth).to be_configured
      expect(described_class.new(client_id: "id", client_secret: "")).not_to be_configured
      expect(described_class.new(client_id: nil, client_secret: "secret")).not_to be_configured
    end
  end

  describe "#exchange_code" do
    it "exchanges the authorization code for tokens and the granted scopes" do
      token_request = stub_google_token("token").with(
        body: hash_including(
          "grant_type" => "authorization_code",
          "code" => "auth-code",
          "redirect_uri" => "http://localhost:3000/google_health/callback",
          "client_id" => "test-client-id",
          "client_secret" => "test-client-secret"
        )
      )

      tokens = oauth.exchange_code("auth-code")

      expect(token_request).to have_been_requested
      expect(tokens.access_token).to eq("ya29.fresh-access-token")
      expect(tokens.refresh_token).to eq("1//refresh-token")
      expect(tokens.expires_at).to be_within(5.seconds).of(3599.seconds.from_now)
      expect(GoogleHealth::Scopes.parse(tokens.scopes)).to match_array(GoogleHealth::Scopes::REQUESTED)
    end

    it "raises an AuthError when Google rejects the code" do
      stub_google_token("token_invalid_grant", status: 400)

      expect { oauth.exchange_code("used-code") }
        .to raise_error(GoogleHealth::AuthError, /invalid_grant: Token has been expired or revoked/)
    end

    it "raises a generic error for other token endpoint failures" do
      stub_request(:post, GoogleHealthHelpers::TOKEN_URL)
        .to_return(status: 400, body: { error: "invalid_client" }.to_json, headers: GoogleHealthHelpers::JSON_HEADERS)

      expect { oauth.exchange_code("code") }.to raise_error(GoogleHealth::Error, /invalid_client/) { |error|
        expect(error).not_to be_a(GoogleHealth::AuthError)
      }
    end
  end

  describe "#refresh" do
    it "returns a new access token; Google doesn't send a new refresh token" do
      stub_google_token("token_refreshed").with(
        body: hash_including("grant_type" => "refresh_token", "refresh_token" => "stored-refresh-token")
      )

      tokens = oauth.refresh("stored-refresh-token")

      expect(tokens.access_token).to eq("ya29.refreshed-access-token")
      expect(tokens.refresh_token).to be_nil
    end

    it "raises an AuthError when the refresh token has been revoked or expired" do
      stub_google_token("token_invalid_grant", status: 400)

      expect { oauth.refresh("dead-token") }.to raise_error(GoogleHealth::AuthError)
    end

    it "raises an AuthError without calling Google when there is no refresh token" do
      expect { oauth.refresh(nil) }.to raise_error(GoogleHealth::AuthError)
    end
  end

  describe "#revoke" do
    it "revokes the token at Google" do
      revoke = stub_request(:post, GoogleHealthHelpers::REVOKE_URL)
        .with(body: { "token" => "stored-refresh-token" }).to_return(status: 200)

      expect(oauth.revoke("stored-refresh-token")).to be(true)
      expect(revoke).to have_been_requested
    end

    it "returns false instead of raising when Google is unreachable" do
      stub_request(:post, GoogleHealthHelpers::REVOKE_URL).to_raise(Faraday::ConnectionFailed.new("down"))

      expect(oauth.revoke("token")).to be(false)
    end
  end
end
