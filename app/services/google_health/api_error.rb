module GoogleHealth
  # A non-auth error response from the Google Health API, parsed from the
  # standard Google error body:
  #
  #   { "error": { "code": 400, "message": "...", "status": "FAILED_PRECONDITION",
  #                "details": [ { "@type": "type.googleapis.com/google.rpc.ErrorInfo",
  #                               "reason": "ACCOUNT_NOT_LINKED", "metadata": { ... } } ] } }
  #
  # https://developers.google.com/health/reference/rest/v4/errors
  class ApiError < Error
    ERROR_INFO_TYPE = "type.googleapis.com/google.rpc.ErrorInfo".freeze

    attr_reader :http_status, :status, :reason, :metadata

    def self.from_response(response)
      error = response.body.is_a?(Hash) ? response.body.fetch("error", {}) : {}
      info = Array(error["details"]).find { |detail| detail["@type"] == ERROR_INFO_TYPE } || {}

      new(
        error["message"].presence || "Google Health API returned HTTP #{response.status}",
        http_status: response.status,
        status: error["status"],
        reason: info["reason"],
        metadata: info["metadata"] || {}
      )
    end

    def initialize(message, http_status: nil, status: nil, reason: nil, metadata: {})
      @http_status = http_status
      @status = status
      @reason = reason
      @metadata = metadata
      super(message)
    end
  end
end
