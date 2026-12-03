module Whoop
  # Connect (OAuth authorization-code flow) and disconnect WHOOP.
  # https://developer.whoop.com/docs/developing/oauth
  class ConnectionsController < ApplicationController
    STATE_SESSION_KEY = :whoop_oauth_state

    before_action :require_credentials, only: %i[new create]

    # GET /whoop/connect
    def new
      state = SecureRandom.urlsafe_base64(32)
      session[STATE_SESSION_KEY] = state
      redirect_to oauth.authorize_url(state: state), allow_other_host: true
    end

    # GET /whoop/callback?code=...&state=...  (or ?error=...&state=...)
    def create
      expected_state = session.delete(STATE_SESSION_KEY)

      if !valid_state?(expected_state, params[:state])
        redirect_to connections_path, alert: "WHOOP connection failed: the sign-in response didn't match this browser session. Please try again."
      elsif params[:error].present?
        redirect_to connections_path, alert: "WHOOP connection was not completed: #{params[:error_description].presence || params[:error]}."
      elsif params[:code].blank?
        redirect_to connections_path, alert: "WHOOP connection failed: no authorization code was returned."
      else
        oauth.exchange_code(params[:code])
        SyncJob.perform_later
        redirect_to connections_path, notice: "WHOOP connected. Importing the last 90 days in the background."
      end
    rescue OAuth::Error => e
      redirect_to connections_path, alert: "WHOOP connection failed: #{e.message}"
    end

    # DELETE /whoop/disconnect
    # Revokes our access at WHOOP (best effort) and forgets the tokens.
    # Imported data stays.
    def destroy
      connection = Connection.for(:whoop)
      if connection
        revoke(connection)
        connection.destroy!
      end

      redirect_to connections_path, notice: "WHOOP disconnected. Previously imported WHOOP data was kept."
    end

    private

    def require_credentials
      return if OAuth.configured?

      redirect_to connections_path, alert: "WHOOP isn't configured. Set WHOOP_CLIENT_ID and WHOOP_CLIENT_SECRET " \
        "in .env (from your app at developer.whoop.com, with redirect URL #{OAuth.redirect_uri}), then restart the server."
    end

    def valid_state?(expected, actual)
      expected.present? && actual.present? && ActiveSupport::SecurityUtils.secure_compare(expected, actual.to_s)
    end

    def revoke(connection)
      # No retries: the user is waiting, and the local tokens go either way.
      Client.new(connection, retry_policy: RetryPolicy.new(max_retries: 0)).revoke_access
    rescue Client::Error, OAuth::Error, Faraday::Error => e
      Rails.logger.warn("[Whoop] Could not revoke WHOOP access: #{e.message}")
    end

    def oauth
      @oauth ||= OAuth.new
    end
  end
end
