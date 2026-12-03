module GoogleHealth
  # JSON client for the Google Health API (v4).
  #
  #   client = GoogleHealth::Client.new(connection)
  #   client.identity                                    # => { "healthUserId" => "...", ... }
  #   client.reconcile("sleep", filter: "...").each { |point| ... }
  #   client.daily_roll_up("steps", start_date:, end_date:).each { |point| ... }
  #
  # It refreshes the access token when it has expired (and once more if the
  # API still answers 401), retries 429/5xx with backoff that honours
  # Retry-After, and turns error bodies into typed errors.
  #
  # Endpoints: https://developers.google.com/health/reference/rest
  # Errors:    https://developers.google.com/health/reference/rest/v4/errors
  # Limits:    https://developers.google.com/health/rate-limits
  class Client
    BASE_URL = "https://health.googleapis.com".freeze
    API_VERSION = "v4".freeze

    # "Google and Fitbit trackers. Excludes manually logged data." Health
    # Compare compares devices, so it asks only for wearable data. Without
    # this, the reconciled stream could include data other apps wrote into
    # Google Health (for example WHOOP via Health Connect).
    # https://developers.google.com/health/reference/rest/v4/users.dataTypes.dataPoints/reconcile
    GOOGLE_WEARABLES = "users/me/dataSourceFamilies/google-wearables".freeze

    RETRYABLE_STATUSES = [ 429, 500, 502, 503, 504 ].freeze
    NETWORK_ERRORS = [ Faraday::ConnectionFailed, Faraday::TimeoutError ].freeze
    MAX_BACKOFF_SECONDS = 60

    attr_reader :connection

    # `sleeper` is injectable so specs can assert on backoff without waiting.
    def initialize(connection, oauth: OAuth.new, max_retries: 3, base_delay: 1.0,
                   sleeper: ->(seconds) { sleep(seconds) }, http: nil)
      @connection = connection
      @oauth = oauth
      @max_retries = max_retries
      @base_delay = base_delay
      @sleeper = sleeper
      @http = http
    end

    # https://developers.google.com/health/reference/rest/v4/users/getIdentity
    def identity
      get("users/me/identity")
    end

    # One de-duplicated stream across the user's sources, oldest pages first
    # as the API returns them. Returns a lazy Enumerator over every page.
    # https://developers.google.com/health/reference/rest/v4/users.dataTypes.dataPoints/reconcile
    def reconcile(data_type, filter:, page_size: nil, data_source_family: GOOGLE_WEARABLES)
      params = { filter:, pageSize: page_size, dataSourceFamily: data_source_family }.compact

      paginate("dataPoints") do |page_token|
        get("users/me/dataTypes/#{data_type}/dataPoints:reconcile", params.merge(pageToken: page_token).compact)
      end
    end

    # Per-day aggregates for [start_date, end_date). The caller keeps the range
    # inside the data type's limit (14 days for heart-rate, 90 for most).
    # https://developers.google.com/health/reference/rest/v4/users.dataTypes.dataPoints/dailyRollUp
    def daily_roll_up(data_type, start_date:, end_date:, data_source_family: GOOGLE_WEARABLES)
      body = {
        range: { start: CivilDate.to_civil_date_time(start_date), end: CivilDate.to_civil_date_time(end_date) },
        windowSizeDays: 1,
        dataSourceFamily: data_source_family
      }

      paginate("rollupDataPoints") do |page_token|
        post("users/me/dataTypes/#{data_type}/dataPoints:dailyRollUp", body.merge(pageToken: page_token).compact)
      end
    end

    def get(path, params = {}) = request(:get, path, params:)

    def post(path, body) = request(:post, path, body:)

    private

    attr_reader :oauth, :max_retries, :base_delay, :sleeper

    def request(method, path, params: nil, body: nil)
      refresh_access_token! if connection.token_expired?

      response = with_retries { perform(method, path, params:, body:) }
      if response.status == 401
        # The token can be revoked or expire early; refresh once and retry.
        refresh_access_token!
        response = with_retries { perform(method, path, params:, body:) }
      end

      handle(response)
    end

    def perform(method, path, params:, body:)
      http.run_request(method, "/#{API_VERSION}/#{path}", body, nil) do |req|
        req.headers["Authorization"] = "Bearer #{connection.access_token}"
        req.params.update(params) if params
      end
    end

    def with_retries
      attempt = 0
      loop do
        begin
          response = yield
        rescue *NETWORK_ERRORS => e
          raise Error, "Could not reach the Google Health API (#{e.message})" if attempt >= max_retries

          attempt += 1
          sleeper.call(backoff(attempt))
          next
        end

        return response unless RETRYABLE_STATUSES.include?(response.status) && attempt < max_retries

        attempt += 1
        sleeper.call(retry_after(response) || backoff(attempt))
      end
    end

    # Exponential backoff with jitter, as the rate-limit guide recommends.
    def backoff(attempt)
      [ base_delay * (2**(attempt - 1)) + rand * base_delay, MAX_BACKOFF_SECONDS ].min
    end

    # The docs don't promise a Retry-After header, but honour it when present
    # (seconds or an HTTP date).
    def retry_after(response)
      value = response.headers["Retry-After"].to_s.strip
      return if value.empty?

      seconds = Integer(value, exception: false) || (Time.httpdate(value) - Time.current).ceil
      seconds.clamp(0, MAX_BACKOFF_SECONDS)
    rescue ArgumentError
      nil
    end

    def handle(response)
      return response.body.presence || {} if response.success?

      error = ApiError.from_response(response)
      if response.status == 401
        raise AuthError, "Google Health rejected the access token (#{error.message}). Connect Google Health again."
      elsif error.reason == "ACCOUNT_NOT_LINKED"
        raise AccountNotLinkedError.new(link_url: error.metadata["redirect_uri"])
      elsif response.status == 429
        raise RateLimitError.new(error.message, http_status: 429, status: error.status, reason: error.reason)
      else
        raise error
      end
    end

    def refresh_access_token!
      tokens = oauth.refresh(connection.refresh_token)
      connection.assign_attributes(
        access_token: tokens.access_token,
        refresh_token: tokens.refresh_token.presence || connection.refresh_token,
        expires_at: tokens.expires_at
      )
      connection.save! if connection.persisted?
    end

    # Pagination helper: yields each page token (nil first) to the block,
    # which fetches that page; enumerates the items under `items_key` until
    # the response has no nextPageToken.
    def paginate(items_key, &fetch_page)
      Enumerator.new do |items|
        page_token = nil
        loop do
          page = fetch_page.call(page_token)
          Array(page[items_key]).each { |item| items << item }
          page_token = page["nextPageToken"].presence
          break if page_token.nil?
        end
      end
    end

    def http
      @http ||= Faraday.new(url: BASE_URL) do |f|
        f.request :json
        f.response :json, content_type: /\bjson/
        f.headers["Accept"] = "application/json"
        f.options.timeout = 30
      end
    end
  end
end
