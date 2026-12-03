require "rails_helper"

RSpec.describe Whoop::Client do
  subject(:client) { described_class.new(connection, oauth: oauth, sleeper: sleeper) }

  let(:connection) { create(:connection, access_token: "old-access", refresh_token: "old-refresh") }
  let(:oauth) { Whoop::OAuth.new(client_id: "client-123", client_secret: "secret-456") }
  let(:sleeps) { [] }
  let(:sleeper) { ->(seconds) { sleeps << seconds } }
  let(:cycles_url) { whoop_url("v2/cycle") }

  def page(records, next_token: nil)
    json_response({ records: records, next_token: next_token }.compact)
  end

  describe "#each_record" do
    let(:start_at) { Time.utc(2026, 11, 1) }
    let(:end_at) { Time.utc(2026, 11, 30) }
    let(:window) { { "limit" => "25", "start" => "2026-11-01T00:00:00.000Z", "end" => "2026-11-30T00:00:00.000Z" } }

    it "follows next_token until the last page" do
      stub_request(:get, cycles_url).with(query: window)
        .to_return(page([ { "id" => 1 }, { "id" => 2 } ], next_token: "page-2"))
      stub_request(:get, cycles_url).with(query: window.merge("nextToken" => "page-2"))
        .to_return(page([ { "id" => 3 } ], next_token: ""))

      ids = client.each_record("v2/cycle", start: start_at, end: end_at).map { |record| record["id"] }

      expect(ids).to eq([ 1, 2, 3 ])
    end

    it "sends the access token as a bearer token" do
      stub = stub_request(:get, cycles_url).with(query: hash_including({}), headers: { "Authorization" => "Bearer old-access" })
        .to_return(page([]))

      client.each_record("v2/cycle").to_a

      expect(stub).to have_been_made.once
    end
  end

  describe "token refresh" do
    it "refreshes an expired token before calling the API" do
      connection.update!(expires_at: 1.minute.ago)
      token_request = stub_whoop_token
      api_request = stub_request(:get, cycles_url).with(headers: { "Authorization" => "Bearer new-access-token" })
        .to_return(page([]))

      client.get("v2/cycle")

      expect(token_request).to have_been_made.once
      expect(api_request).to have_been_made.once
      expect(connection.reload.refresh_token).to eq("new-refresh-token")
    end

    it "refreshes once and retries when WHOOP answers 401" do
      stub_request(:get, cycles_url).with(headers: { "Authorization" => "Bearer old-access" }).to_return(status: 401)
      retried = stub_request(:get, cycles_url).with(headers: { "Authorization" => "Bearer new-access-token" })
        .to_return(page([ { "id" => 1 } ]))
      stub_whoop_token

      expect(client.get("v2/cycle")["records"]).to eq([ { "id" => 1 } ])
      expect(retried).to have_been_made.once
      expect(connection.reload).to be_connected
    end

    it "raises AuthError and flags the connection when the refreshed token is still rejected" do
      stub_request(:get, cycles_url).to_return(status: 401)
      token_request = stub_whoop_token

      expect { client.get("v2/cycle") }.to raise_error(Whoop::Client::AuthError)
      expect(token_request).to have_been_made.once
      expect(connection.reload).to be_needs_reauth
      expect(connection.last_error).to match(/401/)
    end

    it "raises AuthError and flags the connection when the refresh token is rejected" do
      connection.update!(expires_at: 1.minute.ago)
      stub_request(:post, WhoopApiHelpers::WHOOP_TOKEN_URL)
        .to_return(json_response({ error: "invalid_grant", error_description: "Token revoked" }, status: 400))

      expect { client.get("v2/cycle") }.to raise_error(Whoop::Client::AuthError, /Token revoked/)
      expect(connection.reload).to be_needs_reauth
      expect(a_request(:get, cycles_url)).not_to have_been_made
    end
  end

  describe "retries" do
    it "waits for Retry-After on 429 and then succeeds" do
      stub_request(:get, cycles_url)
        .to_return(status: 429, headers: { "Retry-After" => "7" })
        .then.to_return(page([ { "id" => 1 } ]))

      expect(client.get("v2/cycle")["records"].size).to eq(1)
      expect(sleeps).to eq([ 7.0 ])
    end

    it "falls back to X-RateLimit-Reset when a 429 has no Retry-After" do
      stub_request(:get, cycles_url)
        .to_return(status: 429, headers: { "X-RateLimit-Reset" => "12" })
        .then.to_return(page([]))

      client.get("v2/cycle")

      expect(sleeps).to eq([ 12.0 ])
    end

    it "backs off exponentially on 5xx and gives up after the retry budget" do
      stub_request(:get, cycles_url).to_return(status: 503)

      expect { client.get("v2/cycle") }.to raise_error(Whoop::Client::Error) { |error| expect(error.status).to eq(503) }
      expect(sleeps).to eq([ 1.0, 2.0, 4.0 ])
      expect(a_request(:get, cycles_url)).to have_been_made.times(4)
    end

    it "does not wait out a daily rate limit" do
      stub_request(:get, cycles_url).to_return(status: 429, headers: { "X-RateLimit-Reset" => "40000" })

      expect { client.get("v2/cycle") }.to raise_error(Whoop::Client::Error) { |error| expect(error.status).to eq(429) }
      expect(sleeps).to be_empty
    end

    it "retries network failures" do
      stub_request(:get, cycles_url).to_timeout.then.to_return(page([]))

      expect(client.get("v2/cycle")).to eq({ "records" => [] })
      expect(sleeps).to eq([ 1.0 ])
    end

    it "does not retry other client errors" do
      stub_request(:get, cycles_url).to_return(status: 404)

      expect { client.get("v2/cycle") }.to raise_error(Whoop::Client::Error) { |error| expect(error.status).to eq(404) }
      expect(sleeps).to be_empty
    end
  end

  describe "#revoke_access" do
    it "deletes the user's access grant" do
      revoke = stub_request(:delete, whoop_url("v2/user/access")).to_return(status: 204)

      client.revoke_access

      expect(revoke).to have_been_made.once
    end
  end
end
