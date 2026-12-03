require "rails_helper"

RSpec.describe "WHOOP connections" do
  # Starts the flow and returns the state WHOOP would echo back.
  def start_oauth
    get whoop_connect_path
    Rack::Utils.parse_query(URI.parse(response.location).query).fetch("state")
  end

  context "without WHOOP credentials" do
    around do |example|
      previous = ENV.to_h.slice("WHOOP_CLIENT_ID", "WHOOP_CLIENT_SECRET")
      ENV.delete("WHOOP_CLIENT_ID")
      ENV.delete("WHOOP_CLIENT_SECRET")
      example.run
    ensure
      previous.each { |key, value| ENV[key] = value }
    end

    it "explains which environment variables to set" do
      get whoop_connect_path

      expect(response).to redirect_to(connections_path)
      expect(flash[:alert]).to include("WHOOP_CLIENT_ID", "WHOOP_CLIENT_SECRET", "/whoop/callback")
    end
  end

  context "with WHOOP credentials" do
    include_context "with WHOOP credentials"

    describe "GET /whoop/connect" do
      it "redirects to WHOOP with a random state remembered in the session" do
        get whoop_connect_path

        expect(response).to have_http_status(:redirect)
        expect(response.location).to start_with("https://api.prod.whoop.com/oauth/oauth2/auth?")
        state = Rack::Utils.parse_query(URI.parse(response.location).query)["state"]
        expect(state.length).to be >= 8
        expect(session[:whoop_oauth_state]).to eq(state)
      end
    end

    describe "GET /whoop/callback" do
      before do
        stub_whoop_token
        stub_whoop_profile
      end

      it "saves the connection and queues the first sync when the state matches" do
        state = start_oauth

        expect {
          get whoop_callback_path(code: "auth-code", state: state)
        }.to have_enqueued_job(Whoop::SyncJob)

        expect(response).to redirect_to(connections_path)
        expect(flash[:notice]).to include("WHOOP connected")
        expect(Connection.for(:whoop)).to have_attributes(access_token: "new-access-token", external_user_id: "10129")
      end

      it "rejects a mismatched state without exchanging the code" do
        start_oauth

        get whoop_callback_path(code: "auth-code", state: "forged-state-value")

        expect(response).to redirect_to(connections_path)
        expect(flash[:alert]).to include("didn't match")
        expect(a_request(:post, WhoopApiHelpers::WHOOP_TOKEN_URL)).not_to have_been_made
        expect(Connection.count).to eq(0)
      end

      it "rejects a callback when no flow was started" do
        get whoop_callback_path(code: "auth-code", state: "some-state-value")

        expect(flash[:alert]).to include("didn't match")
        expect(Connection.count).to eq(0)
      end

      it "does not accept the same state twice" do
        state = start_oauth
        get whoop_callback_path(code: "auth-code", state: state)

        get whoop_callback_path(code: "auth-code", state: state)

        expect(flash[:alert]).to include("didn't match")
      end

      it "reports an error WHOOP sends back, e.g. when the user denies access" do
        state = start_oauth

        get whoop_callback_path(error: "access_denied", error_description: "The user denied the request", state: state)

        expect(flash[:alert]).to include("The user denied the request")
        expect(Connection.count).to eq(0)
        expect(Whoop::SyncJob).not_to have_been_enqueued
      end

      it "reports a failed code exchange" do
        stub_request(:post, WhoopApiHelpers::WHOOP_TOKEN_URL)
          .to_return(json_response({ error: "invalid_grant", error_description: "Code expired" }, status: 400))
        state = start_oauth

        get whoop_callback_path(code: "stale", state: state)

        expect(response).to redirect_to(connections_path)
        expect(flash[:alert]).to include("Code expired")
      end
    end
  end

  describe "DELETE /whoop/disconnect" do
    it "revokes access at WHOOP and deletes the connection" do
      create(:connection)
      revoke = stub_request(:delete, whoop_url("v2/user/access")).to_return(status: 204)

      delete whoop_disconnect_path

      expect(revoke).to have_been_made.once
      expect(Connection.for(:whoop)).to be_nil
      expect(response).to redirect_to(connections_path)
    end

    it "still disconnects when WHOOP can't be reached" do
      create(:connection)
      stub_request(:delete, whoop_url("v2/user/access")).to_return(status: 500)

      delete whoop_disconnect_path

      expect(Connection.for(:whoop)).to be_nil
      expect(response).to redirect_to(connections_path)
    end
  end
end
