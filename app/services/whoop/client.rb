module Whoop
  # Authenticated access to the WHOOP Developer API (v2) for one Connection.
  #
  #   client = Whoop::Client.new(Connection.for(:whoop))
  #   client.each_record("v2/recovery", start: 1.week.ago, end: Time.current) { |recovery| ... }
  #
  # - Refreshes the access token before a request when it has expired, and once
  #   more if WHOOP still answers 401.
  # - Retries 429/5xx and network errors with backoff (Whoop::RetryPolicy).
  # - Raises AuthError, and flags the connection needs_reauth, when WHOOP won't
  #   accept our credentials any more.
  #
  # API reference: https://developer.whoop.com/api/
  # v1 is no longer supported: https://developer.whoop.com/docs/developing/v1-v2-migration
  class Client
    BASE_URL = "https://api.prod.whoop.com/developer".freeze
    # Collection endpoints accept limit up to 25 (default 10).
    PAGE_SIZE = 25

    class Error < StandardError
      attr_reader :status

      def initialize(message = nil, status: nil)
        super(message)
        @status = status
      end
    end

    class AuthError < Error; end

    attr_reader :connection

    def initialize(connection, oauth: OAuth.new, retry_policy: RetryPolicy.new, sleeper: ->(seconds) { sleep(seconds) })
      @connection = connection
      @oauth = oauth
      @retry_policy = retry_policy
      @sleeper = sleeper
    end

    def get(path, params = {})
      request(:get, path, params)
    end

    # Yields every record of a paginated collection endpoint. WHOOP returns
    # `records` plus a `next_token`; the token goes back as the `nextToken`
    # query parameter until it comes back empty.
    # https://developer.whoop.com/docs/developing/pagination
    #
    # `end` mirrors WHOOP's query parameter name; being a Ruby keyword it is
    # read through the binding.
    def each_record(path, start: nil, end: nil, limit: PAGE_SIZE)
      finish = binding.local_variable_get(:end)
      return enum_for(:each_record, path, start: start, end: finish, limit: limit) unless block_given?

      next_token = nil
      loop do
        page = get(path, { limit: limit, start: timestamp(start), end: timestamp(finish), nextToken: next_token }.compact)
        Array(page["records"]).each { |record| yield record }

        next_token = page["next_token"].presence
        break unless next_token
      end
    end

    # DELETE /v2/user/access revokes the token WHOOP granted us (204 on success).
    def revoke_access
      request(:delete, "v2/user/access")
    end

    private

    attr_reader :oauth, :retry_policy, :sleeper

    def request(method, path, params = {})
      refresh_access_token! if connection.token_expired?

      response = perform_with_retries(method, path, params)
      if response.status == 401
        refresh_access_token!
        response = perform_with_retries(method, path, params)
      end

      parse(response)
    end

    def perform_with_retries(method, path, params)
      attempt = 0
      loop do
        response = perform(method, path, params)
        delay = retry_policy.retryable?(response) && retry_policy.delay_for(attempt, response)
        return response unless delay

        sleeper.call(delay)
        attempt += 1
      rescue Faraday::ConnectionFailed, Faraday::TimeoutError => e
        delay = retry_policy.delay_for(attempt)
        raise Error, "WHOOP API unreachable: #{e.message}" unless delay

        sleeper.call(delay)
        attempt += 1
      end
    end

    def perform(method, path, params)
      http.public_send(method, path, params) do |req|
        req.headers["Authorization"] = "Bearer #{connection.access_token}"
      end
    end

    def parse(response)
      case response.status
      when 200..299
        response.body.presence || {}
      when 401, 403
        flag_needs_reauth!("WHOOP rejected the access token (HTTP #{response.status}). Reconnect WHOOP.")
      else
        raise Error.new("WHOOP API request failed (HTTP #{response.status})", status: response.status)
      end
    end

    def refresh_access_token!
      oauth.refresh(connection)
    rescue OAuth::InvalidGrantError => e
      flag_needs_reauth!(e.message)
    end

    def flag_needs_reauth!(message)
      connection.update!(status: :needs_reauth, last_error: message)
      raise AuthError, message
    end

    def timestamp(time)
      time&.utc&.iso8601(3)
    end

    def http
      # The trailing slash plus relative paths ("v2/...") keep the /developer
      # prefix; a leading slash would replace it.
      @http ||= Faraday.new(url: "#{BASE_URL}/", headers: { "Accept" => "application/json" }) do |f|
        f.response :json, content_type: /\bjson$/
        f.options.timeout = 30
        f.options.open_timeout = 10
      end
    end
  end
end
