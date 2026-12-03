require "rails_helper"

RSpec.describe "Google Health connections" do
  around { |example| with_google_health_credentials { example.run } }

  # Starts the OAuth flow and returns the state the app put in the session.
  def start_oauth_flow
    get google_health_connect_path
    Rack::Utils.parse_query(URI(response.location).query).fetch("state")
  end

  describe "GET /google_health/connect" do
    it "redirects to Google's consent screen with a fresh state" do
      get google_health_connect_path

      expect(response).to have_http_status(:redirect)
      expect(response.location).to start_with("https://accounts.google.com/o/oauth2/v2/auth?")
      query = Rack::Utils.parse_query(URI(response.location).query)
      expect(query["state"]).to be_present
      expect(query["client_id"]).to eq("test-client-id")
    end

    it "explains which env vars to set when the OAuth client isn't configured" do
      with_google_health_credentials(client_id: nil, client_secret: nil) do
        get google_health_connect_path
      end

      expect(response).to redirect_to(connections_path)
      expect(flash[:alert]).to include("GOOGLE_HEALTH_CLIENT_ID", "GOOGLE_HEALTH_CLIENT_SECRET", "/google_health/callback")
    end
  end

  describe "GET /google_health/callback" do
    it "connects the account and enqueues the first sync" do
      state = start_oauth_flow
      stub_google_token("token")
      stub_google_health_identity

      expect {
        get google_health_callback_path, params: { code: "auth-code", state: }
      }.to have_enqueued_job(GoogleHealth::SyncJob)

      expect(response).to redirect_to(connections_path)
      expect(flash[:notice]).to include("Google Health connected")
      expect(Connection.for(:google_health)).to have_attributes(external_user_id: "4815162342-health-user")
    end

    it "rejects a callback whose state doesn't match the session" do
      start_oauth_flow

      get google_health_callback_path, params: { code: "auth-code", state: "forged" }

      expect(response).to redirect_to(connections_path)
      expect(flash[:alert]).to match(/expired or was tampered with/)
      expect(a_request(:post, GoogleHealthHelpers::TOKEN_URL)).not_to have_been_made
      expect(Connection.count).to eq(0)
    end

    it "rejects a callback when no flow was started" do
      get google_health_callback_path, params: { code: "auth-code", state: "anything" }

      expect(flash[:alert]).to match(/expired or was tampered with/)
    end

    it "can't be replayed: the state is single-use" do
      state = start_oauth_flow
      stub_google_token("token")
      stub_google_health_identity
      get google_health_callback_path, params: { code: "auth-code", state: }

      get google_health_callback_path, params: { code: "auth-code", state: }

      expect(flash[:alert]).to match(/expired or was tampered with/)
    end

    it "handles the user declining consent" do
      state = start_oauth_flow

      get google_health_callback_path, params: { error: "access_denied", state: }

      expect(response).to redirect_to(connections_path)
      expect(flash[:alert]).to match(/declined/)
      expect(Connection.count).to eq(0)
    end

    it "tells the user which data won't sync on partial consent" do
      state = start_oauth_flow
      stub_google_token("token_partial")
      stub_google_health_identity

      get google_health_callback_path, params: { code: "auth-code", state: }

      expect(flash[:notice]).to include("You didn't allow access to", "steps", "heart rate")
    end

    it "tells the user to link Fitbit in the Google Health app when the account isn't linked" do
      state = start_oauth_flow
      stub_google_token("token")
      stub_google_health_identity("error_account_not_linked", status: 400)

      expect {
        get google_health_callback_path, params: { code: "auth-code", state: }
      }.not_to have_enqueued_job(GoogleHealth::SyncJob)

      expect(response).to redirect_to(connections_path)
      expect(flash[:alert]).to include("Open the Google Health app")
      expect(Connection.count).to eq(0)
    end
  end

  describe "DELETE /google_health/disconnect" do
    it "revokes the grant and removes the connection" do
      create_google_health_connection
      revoke = stub_request(:post, GoogleHealthHelpers::REVOKE_URL)
        .with(body: { "token" => "stored-refresh-token" }).to_return(status: 200)

      delete google_health_disconnect_path

      expect(revoke).to have_been_requested
      expect(Connection.for(:google_health)).to be_nil
      expect(response).to redirect_to(connections_path)
    end

    it "still disconnects when Google can't revoke the token" do
      create_google_health_connection
      stub_request(:post, GoogleHealthHelpers::REVOKE_URL).to_return(status: 400)

      delete google_health_disconnect_path

      expect(Connection.for(:google_health)).to be_nil
    end
  end
end
