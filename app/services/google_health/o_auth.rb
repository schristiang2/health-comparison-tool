module GoogleHealth
  # Google OAuth 2.0 web-server flow for the Google Health API. The legacy
  # Fitbit OAuth endpoints were turned off in November 2026; Google Health uses
  # plain Google OAuth.
  #
  # Flow and parameters: https://developers.google.com/identity/protocols/oauth2/web-server
  # Google Health specifics (offline access, consent, 7-day test refresh tokens):
  #   https://developers.google.com/health/setup
  class OAuth
    AUTHORIZE_URL = "https://accounts.google.com/o/oauth2/v2/auth".freeze
    TOKEN_URL = "https://oauth2.googleapis.com/token".freeze
    REVOKE_URL = "https://oauth2.googleapis.com/revoke".freeze
    CALLBACK_PATH = "/google_health/callback".freeze

    # What Google's token endpoint returned, normalized. `refresh_token` is nil
    # on a refresh response; Google only sends it on the first exchange (or
    # when prompt=consent forces a new one).
    TokenSet = Data.define(:access_token, :refresh_token, :expires_at, :scopes)

    attr_reader :client_id, :redirect_uri

    def initialize(client_id: ENV["GOOGLE_HEALTH_CLIENT_ID"], client_secret: ENV["GOOGLE_HEALTH_CLIENT_SECRET"],
                   redirect_uri: self.class.redirect_uri, http: nil)
      @client_id = client_id
      @client_secret = client_secret
      @redirect_uri = redirect_uri
      @http = http
    end

    def self.redirect_uri = "#{Rails.configuration.x.app_base_url}#{CALLBACK_PATH}"

    def configured? = client_id.present? && @client_secret.present?

    def authorize_url(state:, scopes: Scopes::REQUESTED)
      query = {
        client_id:,
        redirect_uri:,
        response_type: "code",
        scope: scopes.join(" "),
        access_type: "offline", # we need a refresh token for background syncs
        prompt: "consent", # always return a refresh token, even on reconnect
        include_granted_scopes: "true",
        state:
      }
      "#{AUTHORIZE_URL}?#{query.to_query}"
    end

    def exchange_code(code)
      request_token(grant_type: "authorization_code", code:, redirect_uri:)
    end

    def refresh(refresh_token)
      raise AuthError, "No refresh token stored; connect Google Health again." if refresh_token.blank?

      request_token(grant_type: "refresh_token", refresh_token:)
    end

    # Revoking either token revokes the whole grant. Disconnecting should
    # still work if Google is unreachable or the token is already dead, so
    # failures are reported as false rather than raised.
    def revoke(token)
      return false if token.blank?

      http.post(REVOKE_URL, { token: }).success?
    rescue Faraday::Error
      false
    end

    private

    def request_token(**params)
      response = http.post(TOKEN_URL, params.merge(client_id:, client_secret: @client_secret))
      raise token_error(response) unless response.success?

      body = response.body
      TokenSet.new(
        access_token: body.fetch("access_token"),
        refresh_token: body["refresh_token"],
        expires_at: body["expires_in"] && Time.current + body["expires_in"].to_i.seconds,
        scopes: body["scope"].to_s
      )
    end

    # Token endpoint errors look like { "error": "invalid_grant", "error_description": "..." }.
    # invalid_grant means the code or refresh token is expired or revoked, so
    # the user has to authorize again.
    def token_error(response)
      body = response.body.is_a?(Hash) ? response.body : {}
      message = [ body["error"], body["error_description"] ].compact.join(": ").presence ||
        "HTTP #{response.status}"

      if body["error"] == "invalid_grant" || response.status == 401
        AuthError.new("Google rejected the stored credentials (#{message}). Connect Google Health again.")
      else
        Error.new("Google OAuth token request failed (#{message}).")
      end
    end

    def http
      @http ||= Faraday.new do |f|
        f.request :url_encoded
        f.response :json, content_type: /\bjson/
        f.options.timeout = 15
      end
    end
  end
end
