require "rails_helper"

RSpec.describe Whoop::RetryPolicy do
  include ActiveSupport::Testing::TimeHelpers

  subject(:policy) { described_class.new(max_retries: 3, base_delay: 1.0, max_delay: 60.0) }

  def response(status, headers = {})
    instance_double(Faraday::Response, status: status, headers: Faraday::Utils::Headers.new(headers))
  end

  describe "#retryable?" do
    it "retries rate limits and server errors only" do
      expect([ 429, 500, 502, 503, 504 ].map { |status| policy.retryable?(response(status)) }).to all(be(true))
      expect([ 400, 401, 403, 404 ].map { |status| policy.retryable?(response(status)) }).to all(be(false))
    end
  end

  describe "#delay_for" do
    it "backs off exponentially without server hints" do
      expect((0..2).map { |attempt| policy.delay_for(attempt, response(503)) }).to eq([ 1.0, 2.0, 4.0 ])
    end

    it "gives up once the retry budget is spent" do
      expect(policy.delay_for(3, response(503))).to be_nil
    end

    it "honors Retry-After in seconds" do
      expect(policy.delay_for(0, response(429, "Retry-After" => "5"))).to eq(5.0)
    end

    it "honors Retry-After as an HTTP date" do
      travel_to(Time.utc(2026, 12, 1, 12, 0, 0)) do
        expect(policy.delay_for(0, response(503, "Retry-After" => "Tue, 01 Dec 2026 12:00:30 GMT"))).to eq(30.0)
      end
    end

    it "uses X-RateLimit-Reset for a 429 without Retry-After" do
      expect(policy.delay_for(0, response(429, "X-RateLimit-Reset" => "20"))).to eq(20.0)
    end

    it "gives up when the server asks for a longer wait than max_delay" do
      expect(policy.delay_for(0, response(429, "Retry-After" => "3600"))).to be_nil
    end

    it "backs off after a network error (no response)" do
      expect(policy.delay_for(1)).to eq(2.0)
    end
  end
end
