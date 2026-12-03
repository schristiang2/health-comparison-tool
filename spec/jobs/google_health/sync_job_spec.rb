require "rails_helper"

RSpec.describe GoogleHealth::SyncJob do
  it "does nothing when Google Health isn't connected" do
    allow(GoogleHealth::Sync).to receive(:call)

    described_class.perform_now

    expect(GoogleHealth::Sync).not_to have_received(:call)
    expect(ImportRun.count).to eq(0)
  end

  it "does nothing while the connection needs the user to reconnect" do
    create_google_health_connection(status: :needs_reauth)
    allow(GoogleHealth::Sync).to receive(:call)

    described_class.perform_now

    expect(GoogleHealth::Sync).not_to have_received(:call)
  end

  it "syncs a connected account" do
    connection = create_google_health_connection
    allow(GoogleHealth::Sync).to receive(:call)

    described_class.perform_now

    expect(GoogleHealth::Sync).to have_received(:call).with(connection)
  end

  it "retries a connection whose last sync failed with an API error" do
    connection = create_google_health_connection(status: :error, last_error: "503")
    allow(GoogleHealth::Sync).to receive(:call)

    described_class.perform_now

    expect(GoogleHealth::Sync).to have_received(:call).with(connection)
  end

  it "records failures on the import run instead of raising" do
    create_google_health_connection(expires_at: 1.minute.ago)
    stub_google_token("token_invalid_grant", status: 400)

    expect { described_class.perform_now }.not_to raise_error
    expect(ImportRun.sole).to be_failed
    expect(Connection.for(:google_health)).to be_needs_reauth
  end
end
