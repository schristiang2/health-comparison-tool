require "rails_helper"

RSpec.describe Whoop::OAuth do
  include ActiveSupport::Testing::TimeHelpers

  subject(:oauth) do
    described_class.new(client_id: "client-123", client_secret: "secret-456", redirect_uri: "http://localhost:3000/whoop/callback")
  end

  describe ".redirect_uri" do
    it "builds the callback URL from the app base URL" do
      expect(described_class.redirect_uri).to eq("#{Rails.configuration.x.app_base_url}/whoop/callback")
    end
  end

  describe "#authorize_url" do
    it "points at WHOOP's authorization endpoint with the client, scopes and state" do
      uri = URI.parse(oauth.authorize_url(state: "state-abc-123"))
      query = Rack::Utils.parse_query(uri.query)

      expect("#{uri.scheme}://#{uri.host}#{uri.path}").to eq("https://api.prod.whoop.com/oauth/oauth2/auth")
      expect(query).to include(
        "response_type" => "code",
        "client_id" => "client-123",
        "redirect_uri" => "http://localhost:3000/whoop/callback",
        "state" => "state-abc-123"
      )
      expect(query["scope"].split).to include("offline", "read:recovery", "read:cycles", "read:sleep", "read:workout", "read:profile")
    end

    it "rejects a state shorter than the eight characters WHOOP requires" do
      expect { oauth.authorize_url(state: "short") }.to raise_error(ArgumentError)
    end
  end

  describe "#exchange_code" do
    around { |example| travel_to(Time.zone.parse("2026-12-01 12:00")) { example.run } }

    it "stores tokens, expiry, scopes and the WHOOP user id on the whoop connection" do
      token_request = stub_whoop_token.with(body: hash_including(
        "grant_type" => "authorization_code", "code" => "auth-code",
        "redirect_uri" => "http://localhost:3000/whoop/callback",
        "client_id" => "client-123", "client_secret" => "secret-456"
      ))
      profile_request = stub_whoop_profile.with(headers: { "Authorization" => "Bearer new-access-token" })

      connection = oauth.exchange_code("auth-code")

      expect(token_request).to have_been_made.once
      expect(profile_request).to have_been_made.once
      expect(connection).to be_persisted
      expect(connection.reload).to have_attributes(
        provider: "whoop",
        access_token: "new-access-token",
        refresh_token: "new-refresh-token",
        expires_at: Time.zone.parse("2026-12-01 13:00"),
        scopes: "offline read:profile read:recovery read:cycles read:sleep read:workout",
        external_user_id: "10129",
        status: "connected"
      )
    end

    it "reconnects an existing connection that needed re-authorization" do
      existing = create(:connection, :needs_reauth, external_user_id: "10129", last_synced_at: 1.day.ago)
      stub_whoop_token
      stub_whoop_profile

      oauth.exchange_code("auth-code")

      expect(Connection.count).to eq(1)
      expect(existing.reload).to have_attributes(status: "connected", last_error: nil, access_token: "new-access-token")
      expect(existing.last_synced_at).to be_present
    end

    it "starts the sync history over when a different WHOOP account connects" do
      existing = create(:connection, external_user_id: "99999", last_synced_at: 1.day.ago)
      stub_whoop_token
      stub_whoop_profile

      oauth.exchange_code("auth-code")

      expect(existing.reload).to have_attributes(external_user_id: "10129", last_synced_at: nil)
    end

    it "raises InvalidGrantError when WHOOP rejects the code" do
      stub_request(:post, WhoopApiHelpers::WHOOP_TOKEN_URL)
        .to_return(json_response({ error: "invalid_grant", error_description: "The authorization code has expired" }, status: 400))

      expect { oauth.exchange_code("stale") }
        .to raise_error(Whoop::OAuth::InvalidGrantError, /authorization code has expired/)
      expect(Connection.count).to eq(0)
    end
  end

  describe "#refresh" do
    let(:connection) { create(:connection, access_token: "old-access", refresh_token: "old-refresh", expires_at: 1.minute.ago) }

    around { |example| travel_to(Time.zone.parse("2026-12-01 12:00")) { example.run } }

    it "swaps in the new tokens WHOOP returns" do
      token_request = stub_whoop_token.with(body: hash_including(
        "grant_type" => "refresh_token", "refresh_token" => "old-refresh", "scope" => "offline",
        "client_id" => "client-123", "client_secret" => "secret-456"
      ))

      oauth.refresh(connection)

      expect(token_request).to have_been_made.once
      expect(connection.reload).to have_attributes(
        access_token: "new-access-token",
        refresh_token: "new-refresh-token",
        expires_at: Time.zone.parse("2026-12-01 13:00")
      )
    end

    it "raises InvalidGrantError when the refresh token is rejected" do
      stub_request(:post, WhoopApiHelpers::WHOOP_TOKEN_URL)
        .to_return(json_response({ error: "invalid_grant" }, status: 400))

      expect { oauth.refresh(connection) }.to raise_error(Whoop::OAuth::InvalidGrantError)
      expect(connection.reload.access_token).to eq("old-access")
    end

    it "raises a plain Error (not InvalidGrantError) when WHOOP is down" do
      stub_request(:post, WhoopApiHelpers::WHOOP_TOKEN_URL).to_return(status: 503, body: "")

      expect { oauth.refresh(connection) }.to raise_error(Whoop::OAuth::Error) { |error|
        expect(error).not_to be_a(Whoop::OAuth::InvalidGrantError)
      }
    end

    it "raises InvalidGrantError without calling WHOOP when there is no refresh token" do
      connection.update!(refresh_token: nil)

      expect { oauth.refresh(connection) }.to raise_error(Whoop::OAuth::InvalidGrantError)
      expect(a_request(:post, WhoopApiHelpers::WHOOP_TOKEN_URL)).not_to have_been_made
    end
  end
end
