module GoogleHealth
  # HTTP 429 RESOURCE_EXHAUSTED that was still failing after every retry.
  # https://developers.google.com/health/rate-limits
  class RateLimitError < ApiError; end
end
