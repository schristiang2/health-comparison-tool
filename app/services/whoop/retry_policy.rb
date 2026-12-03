module Whoop
  # Decides whether and how long to wait before retrying a WHOOP API request.
  #
  # WHOOP returns 429 once a client passes 100 requests/minute or 10,000/day
  # and reports the window in X-RateLimit-* headers:
  # https://developer.whoop.com/docs/developing/rate-limiting
  # The docs don't mention Retry-After, but it is honored if present.
  #
  # Waiting is left to the caller (see Whoop::Client's `sleeper:`), which keeps
  # this class pure and the specs free of real sleeps.
  class RetryPolicy
    RETRYABLE_STATUSES = [ 429, 500, 502, 503, 504 ].freeze

    attr_reader :max_retries

    def initialize(max_retries: 3, base_delay: 1.0, max_delay: 60.0)
      @max_retries = max_retries
      @base_delay = base_delay
      @max_delay = max_delay
    end

    def retryable?(response)
      RETRYABLE_STATUSES.include?(response.status)
    end

    # Seconds to wait before the next attempt, or nil to give up. `attempt` is
    # the number of retries already made. `response` is nil after a network
    # error. A server-requested wait longer than max_delay (e.g. the daily
    # limit) gives up rather than blocking a worker for hours.
    def delay_for(attempt, response = nil)
      return if attempt >= max_retries

      delay = server_requested_delay(response) || @base_delay * (2**attempt)
      delay if delay <= @max_delay
    end

    private

    def server_requested_delay(response)
      return unless response

      retry_after(response.headers["Retry-After"]) ||
        (response.status == 429 && seconds(response.headers["X-RateLimit-Reset"]))
    end

    # Retry-After is either delay-seconds or an HTTP-date (RFC 9110 §10.2.3).
    def retry_after(value)
      return if value.blank?

      seconds(value) || [ Time.httpdate(value) - Time.now, 0 ].max
    rescue ArgumentError
      nil
    end

    def seconds(value)
      number = Float(value.to_s, exception: false)
      number && [ number, 0 ].max
    end
  end
end
