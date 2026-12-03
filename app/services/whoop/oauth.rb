module Whoop
  # WHOOP's OAuth 2.0 authorization-code flow.
  #
  # Docs: https://developer.whoop.com/docs/developing/oauth
  #   - Authorization URL: https://api.prod.whoop.com/oauth/oauth2/auth
  #   - Token URL:         https://api.prod.whoop.com/oauth/oauth2/token
  #   - `state` is required and must be at least eight characters.
  #   - The `offline` scope is what returns a refresh token.
  #   - Each refresh invalidates the previous access AND refresh token, and
  #     simultaneous refreshes race (only the first one wins), so refreshes are
  #     serialized with a row lock on the connection.
  class OAuth
    AUTHORIZE_URL = "https://api.prod.whoop.com/oauth/oauth2/auth".freeze
    TOKEN_URL = "https://api.prod.whoop.com/oauth/oauth2/token".freeze
    # https://developer.whoop.com/api/#tag/User
    PROFILE_PATH = "v2/user/profile/basic".freeze

    # Least privilege: only what Whoop::Sync reads, plus `offline` for a
    # refresh token and `read:profile` for the WHOOP user id.
    SCOPES = %w[offline read:profile read:recovery read:cycles read:sleep read:workout].freeze
    MIN_STATE_LENGTH = 8

    class Error < StandardError; end
    # The grant was rejected (revoked, expired or already-used refresh token).
    # Only the user can fix this by reconnecting.
    class InvalidGrantError < Error; end

    def self.configured?
      ENV["WHOOP_CLIENT_ID"].present? && ENV["WHOOP_CLIENT_SECRET"].present?
    end

    def self.redirect_uri
      "#{Rails.configuration.x.app_base_url}/whoop/callback"
    end

    def initialize(client_id: ENV["WHOOP_CLIENT_ID"], client_secret: ENV["WHOOP_CLIENT_SECRET"],
                   redirect_uri: self.class.redirect_uri)
      @client_id = client_id
      @client_secret = client_secret
      @redirect_uri = redirect_uri
    end

    def authorize_url(state:)
      if state.to_s.length < MIN_STATE_LENGTH
        raise ArgumentError, "state must be at least #{MIN_STATE_LENGTH} characters"
      end

      query = {
        response_type: "code",
        client_id: @client_id,
        redirect_uri: @redirect_uri,
        scope: SCOPES.join(" "),
        state: state
      }
      "#{AUTHORIZE_URL}?#{query.to_query}"
    end

    # Trades the callback's authorization code for tokens, looks up the WHOOP
    # user id and saves everything on the single WHOOP connection.
    def exchange_code(code)
      token = request_token(grant_type: "authorization_code", code: code, redirect_uri: @redirect_uri)
      profile = fetch_profile(token.fetch("access_token"))

      connection = Connection.find_or_initialize_by(provider: "whoop")
      whoop_user_id = profile.fetch("user_id").to_s
      # A different WHOOP account means none of the existing sync history applies.
      connection.last_synced_at = nil if connection.external_user_id.present? && connection.external_user_id != whoop_user_id

      connection.assign_attributes(external_user_id: whoop_user_id, status: :connected, last_error: nil)
      assign_token(connection, token)
      connection.save!
      connection
    end

    def refresh(connection)
      stale_access_token = connection.access_token

      connection.with_lock do
        # with_lock reloads the row. If another worker refreshed while we waited
        # for the lock, its tokens are already here and ours are invalid.
        next if connection.access_token != stale_access_token

        raise InvalidGrantError, "WHOOP connection has no refresh token" if connection.refresh_token.blank?

        token = request_token(grant_type: "refresh_token", refresh_token: connection.refresh_token, scope: "offline")
        assign_token(connection, token)
        connection.save!
      end

      connection
    end

    private

    def request_token(**params)
      response = http.post(TOKEN_URL, params.merge(client_id: @client_id, client_secret: @client_secret))
      return response.body if response.success? && response.body.is_a?(Hash)

      # 4xx means WHOOP rejected the grant itself; 5xx is worth retrying later.
      error_class = response.status.between?(400, 499) ? InvalidGrantError : Error
      raise error_class, "WHOOP token request failed (HTTP #{response.status}): #{error_description(response)}"
    rescue Faraday::Error => e
      raise Error, "WHOOP token request failed: #{e.message}"
    end

    def fetch_profile(access_token)
      response = http.get("#{Client::BASE_URL}/#{PROFILE_PATH}", nil, { "Authorization" => "Bearer #{access_token}" })
      return response.body if response.success? && response.body.is_a?(Hash)

      raise Error, "Could not load the WHOOP profile (HTTP #{response.status})"
    rescue Faraday::Error => e
      raise Error, "Could not load the WHOOP profile: #{e.message}"
    end

    def assign_token(connection, token)
      connection.access_token = token.fetch("access_token")
      # Keep the old refresh token only if WHOOP didn't send a new one.
      connection.refresh_token = token["refresh_token"].presence || connection.refresh_token
      connection.expires_at = token["expires_in"] && Time.current + token["expires_in"].to_i.seconds
      connection.scopes = token["scope"].presence || connection.scopes
    end

    def error_description(response)
      body = response.body
      return body.to_s.truncate(200) unless body.is_a?(Hash)

      body["error_description"].presence || body["error"].presence || body.to_json.truncate(200)
    end

    def http
      @http ||= Faraday.new do |f|
        f.request :url_encoded
        f.response :json, content_type: /\bjson$/
        f.options.timeout = 15
        f.options.open_timeout = 5
      end
    end
  end
end
