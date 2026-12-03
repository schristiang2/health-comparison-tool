module GoogleHealth
  # Connect / disconnect Google Health (Fitbit) with Google OAuth 2.0.
  class ConnectionsController < ApplicationController
    STATE_SESSION_KEY = :google_health_oauth_state

    # GET /google_health/connect
    def new
      unless oauth.configured?
        redirect_to connections_path, alert: missing_credentials_message
        return
      end

      state = SecureRandom.urlsafe_base64(32)
      session[STATE_SESSION_KEY] = state
      redirect_to oauth.authorize_url(state:), allow_other_host: true
    end

    # GET /google_health/callback
    def create
      # Single-use: deleting it means a callback URL can't be replayed.
      expected_state = session.delete(STATE_SESSION_KEY)
      unless valid_state?(expected_state)
        redirect_to connections_path, alert: "Google Health sign-in expired or was tampered with. Please try again."
        return
      end
      return redirect_to(connections_path, alert: denied_message) if params[:error].present?

      result = ConnectAccount.new(oauth:).call(code: params.require(:code))
      SyncJob.perform_later
      redirect_to connections_path, notice: connected_message(result)
    rescue ActionController::ParameterMissing
      redirect_to connections_path, alert: "Google didn't return an authorization code. Please try again."
    rescue GoogleHealth::Error => e
      redirect_to connections_path, alert: e.message
    end

    # DELETE /google_health/disconnect
    # Revokes the grant at Google and forgets the tokens. Synced data stays.
    def destroy
      if (connection = Connection.for(:google_health))
        oauth.revoke(connection.refresh_token.presence || connection.access_token)
        connection.destroy!
      end
      redirect_to connections_path, notice: "Google Health disconnected. Data already synced has been kept."
    end

    private

    def oauth = @oauth ||= OAuth.new

    def valid_state?(expected_state)
      expected_state.present? && params[:state].present? &&
        ActiveSupport::SecurityUtils.secure_compare(expected_state, params[:state].to_s)
    end

    def denied_message
      if params[:error] == "access_denied"
        "Google Health access was declined, so nothing was connected."
      else
        "Google sign-in failed (#{params[:error]}). Please try again."
      end
    end

    def connected_message(result)
      message = "Google Health connected. Your first sync has started."
      return message unless result.partial?

      "#{message} You didn't allow access to #{Scopes.describe(result.missing_scopes)}, " \
        "so that data won't be synced. Reconnect to grant it."
    end

    def missing_credentials_message
      "Google Health isn't set up yet. Create an OAuth client in Google Cloud with the Google Health API enabled, " \
        "set GOOGLE_HEALTH_CLIENT_ID and GOOGLE_HEALTH_CLIENT_SECRET (see .env.example), " \
        "and add #{oauth.redirect_uri} as an authorized redirect URI."
    end
  end
end
