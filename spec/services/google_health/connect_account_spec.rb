require "rails_helper"

RSpec.describe GoogleHealth::ConnectAccount do
  subject(:connect) { described_class.new(oauth: google_health_oauth) }

  it "saves the connection with tokens, granted scopes and the Google Health user id" do
    stub_google_token("token")
    stub_google_health_identity.with(headers: { "Authorization" => "Bearer ya29.fresh-access-token" })

    result = connect.call(code: "auth-code")

    expect(result).not_to be_partial
    expect(result.connection.reload).to have_attributes(
      provider: "google_health",
      status: "connected",
      access_token: "ya29.fresh-access-token",
      refresh_token: "1//refresh-token",
      external_user_id: "4815162342-health-user"
    )
    expect(GoogleHealth::Scopes.parse(result.connection.scopes)).to match_array(GoogleHealth::Scopes::REQUESTED)
  end

  it "reports the scopes the user unticked on partial consent" do
    stub_google_token("token_partial")
    stub_google_health_identity

    result = connect.call(code: "auth-code")

    expect(result).to be_partial
    expect(result.missing_scopes).to contain_exactly(
      GoogleHealth::Scopes::ACTIVITY_AND_FITNESS, GoogleHealth::Scopes::HEALTH_METRICS
    )
    expect(result.connection.scopes).to eq(GoogleHealth::Scopes::SLEEP)
  end

  it "refuses to connect when no Google Health scope was granted" do
    stub_google_token("token_no_health_scopes")

    expect { connect.call(code: "auth-code") }.to raise_error(described_class::NoScopesGrantedError)
    expect(Connection.count).to eq(0)
  end

  it "doesn't save the connection when the account isn't linked to Google Health" do
    stub_google_token("token")
    stub_google_health_identity("error_account_not_linked", status: 400)

    expect { connect.call(code: "auth-code") }.to raise_error(GoogleHealth::AccountNotLinkedError)
    expect(Connection.count).to eq(0)
  end

  it "reconnects an existing connection, clearing needs_reauth" do
    existing = create_google_health_connection(status: :needs_reauth, last_error: "revoked")
    stub_google_token("token")
    stub_google_health_identity

    connect.call(code: "auth-code")

    expect(existing.reload).to have_attributes(status: "connected", last_error: nil,
                                               access_token: "ya29.fresh-access-token")
  end
end
