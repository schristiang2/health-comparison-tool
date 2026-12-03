# WebMock helpers for WHOOP API specs. Fixtures in spec/fixtures/files/whoop
# follow the response shapes at https://developer.whoop.com/api/.
module WhoopApiHelpers
  WHOOP_API_URL = "https://api.prod.whoop.com/developer".freeze
  WHOOP_TOKEN_URL = "https://api.prod.whoop.com/oauth/oauth2/token".freeze

  def whoop_fixture(name)
    Rails.root.join("spec/fixtures/files/whoop/#{name}.json").read
  end

  def whoop_json(name)
    JSON.parse(whoop_fixture(name))
  end

  def json_response(body, status: 200, headers: {})
    {
      status: status,
      body: body.is_a?(String) ? body : body.to_json,
      headers: { "Content-Type" => "application/json" }.merge(headers)
    }
  end

  def whoop_url(path)
    "#{WHOOP_API_URL}/#{path}"
  end

  # Stubs a collection endpoint for any query (start/end/limit/nextToken).
  def stub_whoop_collection(path, fixture)
    stub_request(:get, whoop_url(path))
      .with(query: hash_including({}))
      .to_return(json_response(whoop_fixture(fixture)))
  end

  def stub_whoop_collections
    stub_whoop_collection("v2/activity/sleep", "sleeps")
    stub_whoop_collection("v2/recovery", "recoveries")
    stub_whoop_collection("v2/cycle", "cycles")
    stub_whoop_collection("v2/activity/workout", "workouts")
  end

  def stub_whoop_token(fixture: "token", status: 200)
    stub_request(:post, WHOOP_TOKEN_URL).to_return(json_response(whoop_fixture(fixture), status: status))
  end

  def stub_whoop_profile
    stub_request(:get, whoop_url("v2/user/profile/basic")).to_return(json_response(whoop_fixture("profile")))
  end
end

RSpec.shared_context "with WHOOP credentials" do
  around do |example|
    previous = ENV.to_h.slice("WHOOP_CLIENT_ID", "WHOOP_CLIENT_SECRET")
    ENV["WHOOP_CLIENT_ID"] = "test-client-id"
    ENV["WHOOP_CLIENT_SECRET"] = "test-client-secret"
    example.run
  ensure
    %w[WHOOP_CLIENT_ID WHOOP_CLIENT_SECRET].each { |key| ENV[key] = previous[key] }
  end
end

RSpec.configure do |config|
  config.include WhoopApiHelpers
end
