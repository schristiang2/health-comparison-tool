require "rails_helper"

RSpec.describe GoogleHealth::Client do
  subject(:client) { described_class.new(connection, oauth: google_health_oauth, sleeper:) }

  let(:connection) { create_google_health_connection }
  let(:sleeps) { [] }
  let(:sleeper) { ->(seconds) { sleeps << seconds } }
  let(:identity_url) { "#{GoogleHealthHelpers::API_ROOT}/identity" }

  describe "#identity" do
    it "returns the Google Health user id, sending the bearer token" do
      stub_google_health_identity.with(headers: { "Authorization" => "Bearer stored-access-token" })

      expect(client.identity).to include("healthUserId" => "4815162342-health-user")
    end

    it "raises AccountNotLinkedError with a helpful message when Fitbit isn't linked" do
      stub_google_health_identity("error_account_not_linked", status: 400)

      expect { client.identity }.to raise_error(GoogleHealth::AccountNotLinkedError) { |error|
        expect(error.message).to include("Open the Google Health app").and include("link your Fitbit account")
        expect(error.link_url).to eq("https://fitbit.google.com/auth/signup")
      }
    end
  end

  describe "token refresh" do
    it "refreshes an expired access token before calling the API and saves it" do
      connection.update!(expires_at: 1.minute.ago)
      stub_google_token("token_refreshed")
      api = stub_google_health_identity.with(headers: { "Authorization" => "Bearer ya29.refreshed-access-token" })

      client.identity

      expect(api).to have_been_requested
      expect(connection.reload).to have_attributes(
        access_token: "ya29.refreshed-access-token",
        refresh_token: "stored-refresh-token"
      )
      expect(connection.expires_at).to be_future
    end

    it "refreshes once and retries when the API answers 401" do
      stub_request(:get, identity_url)
        .with(headers: { "Authorization" => "Bearer stored-access-token" })
        .to_return(google_health_response("error_unauthenticated", status: 401))
      stub_google_token("token_refreshed")
      retried = stub_request(:get, identity_url)
        .with(headers: { "Authorization" => "Bearer ya29.refreshed-access-token" })
        .to_return(google_health_response("identity"))

      expect(client.identity).to include("healthUserId" => "4815162342-health-user")
      expect(retried).to have_been_requested.once
    end

    it "raises AuthError when the API still answers 401 after a refresh" do
      api = stub_request(:get, identity_url).to_return(google_health_response("error_unauthenticated", status: 401))
      token = stub_google_token("token_refreshed")

      expect { client.identity }.to raise_error(GoogleHealth::AuthError)
      expect(token).to have_been_requested.once
      expect(api).to have_been_requested.twice
    end

    it "raises AuthError when the refresh token has been revoked" do
      connection.update!(expires_at: 1.minute.ago)
      stub_google_token("token_invalid_grant", status: 400)

      expect { client.identity }.to raise_error(GoogleHealth::AuthError)
    end
  end

  describe "retries" do
    it "retries a 429, waiting as long as Retry-After asks" do
      stub_request(:get, identity_url).to_return(
        google_health_response("error_rate_limited", status: 429, headers: { "Retry-After" => "7" }),
        google_health_response("identity")
      )

      expect(client.identity).to include("healthUserId")
      expect(sleeps).to eq([ 7 ])
    end

    it "backs off exponentially on 5xx responses when there is no Retry-After" do
      stub_request(:get, identity_url).to_return(
        google_health_response("error_unavailable", status: 503),
        google_health_response("error_unavailable", status: 503),
        google_health_response("identity")
      )

      client.identity

      expect(sleeps.size).to eq(2)
      expect(sleeps[0]).to be_between(1.0, 2.0)
      expect(sleeps[1]).to be_between(2.0, 3.0)
    end

    it "gives up after max_retries and raises a RateLimitError" do
      api = stub_request(:get, identity_url)
        .to_return(google_health_response("error_rate_limited", status: 429, headers: { "Retry-After" => "1" }))

      expect { client.identity }.to raise_error(GoogleHealth::RateLimitError) { |error|
        expect(error.http_status).to eq(429)
        expect(error.status).to eq("RESOURCE_EXHAUSTED")
      }
      expect(api).to have_been_requested.times(4)
      expect(sleeps).to eq([ 1, 1, 1 ])
    end

    it "retries network failures" do
      stub_request(:get, identity_url)
        .to_raise(Faraday::ConnectionFailed.new("connection reset"))
        .then.to_return(google_health_response("identity"))

      expect(client.identity).to include("healthUserId")
      expect(sleeps.size).to eq(1)
    end

    it "does not retry client errors" do
      api = stub_request(:get, identity_url).to_return(
        status: 400, headers: GoogleHealthHelpers::JSON_HEADERS,
        body: { error: { code: 400, message: "Invalid filter", status: "INVALID_ARGUMENT" } }.to_json
      )

      expect { client.identity }.to raise_error(GoogleHealth::ApiError, "Invalid filter")
      expect(api).to have_been_requested.once
      expect(sleeps).to be_empty
    end
  end

  describe "#reconcile" do
    it "sends the filter and wearables data source family, and follows nextPageToken" do
      filter = 'sleep.interval.civil_end_time >= "2026-11-27T00:00:00"'
      first = stub_request(:get, google_health_reconcile_url("sleep"))
        .with(query: { "filter" => filter, "pageSize" => "25",
                       "dataSourceFamily" => "users/me/dataSourceFamilies/google-wearables" })
        .to_return(google_health_response("sleep_page_1"))
      second = stub_request(:get, google_health_reconcile_url("sleep"))
        .with(query: hash_including("pageToken" => "sleep-page-2", "filter" => filter))
        .to_return(google_health_response("sleep_page_2"))

      points = client.reconcile("sleep", filter:, page_size: 25).to_a

      expect(points.map { |point| point["dataPointName"] }).to eq(
        %w[users/me/dataTypes/sleep/dataPoints/sleep-night-1130 users/me/dataTypes/sleep/dataPoints/sleep-nap-1130]
      )
      expect(first).to have_been_requested.once
      expect(second).to have_been_requested.once
    end
  end

  describe "#daily_roll_up" do
    it "posts a civil date range with one-day windows" do
      api = stub_request(:post, google_health_daily_roll_up_url("steps")).with(
        body: {
          range: {
            start: { date: { year: 2026, month: 11, day: 29 }, time: { hours: 0, minutes: 0, seconds: 0, nanos: 0 } },
            end: { date: { year: 2026, month: 12, day: 2 }, time: { hours: 0, minutes: 0, seconds: 0, nanos: 0 } }
          },
          windowSizeDays: 1,
          dataSourceFamily: "users/me/dataSourceFamilies/google-wearables"
        }
      ).to_return(google_health_response("steps_daily_rollup"))

      points = client.daily_roll_up("steps", start_date: Date.new(2026, 11, 29), end_date: Date.new(2026, 12, 2)).to_a

      expect(api).to have_been_requested
      expect(points.size).to eq(3)
      expect(points.first.dig("steps", "countSum")).to eq("8430")
    end
  end
end
