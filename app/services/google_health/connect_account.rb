module GoogleHealth
  # Finishes the OAuth callback: exchanges the code, checks which scopes the
  # user actually granted, confirms the Google account is linked to Google
  # Health, and saves the Connection with the Google Health user id.
  #
  # Following the migration guide, an account that isn't linked is not saved
  # as connected: https://developers.google.com/health/migration
  class ConnectAccount
    class NoScopesGrantedError < Error
      def initialize
        super("Google Health access wasn't granted. Connect again and allow at least one of the data categories.")
      end
    end

    Result = Data.define(:connection, :missing_scopes) do
      def partial? = missing_scopes.any?
    end

    def initialize(oauth: OAuth.new)
      @oauth = oauth
    end

    def call(code:)
      tokens = @oauth.exchange_code(code)
      raise NoScopesGrantedError if Scopes.granted(tokens.scopes).empty?

      connection = Connection.find_or_initialize_by(provider: "google_health")
      connection.assign_attributes(
        access_token: tokens.access_token,
        refresh_token: tokens.refresh_token.presence || connection.refresh_token,
        expires_at: tokens.expires_at,
        scopes: tokens.scopes,
        status: :connected,
        last_error: nil
      )

      # Raises AccountNotLinkedError before anything is saved.
      identity = Client.new(connection, oauth: @oauth).identity
      connection.update!(external_user_id: identity.fetch("healthUserId"))

      Result.new(connection:, missing_scopes: Scopes.missing(tokens.scopes))
    end
  end
end
