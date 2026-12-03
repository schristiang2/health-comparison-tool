require "rails_helper"

RSpec.describe Whoop::SyncJob do
  it "does nothing when WHOOP isn't connected" do
    allow(Whoop::Sync).to receive(:call)

    described_class.perform_now

    expect(Whoop::Sync).not_to have_received(:call)
  end

  it "does nothing while the connection needs re-authorization" do
    create(:connection, :needs_reauth)
    allow(Whoop::Sync).to receive(:call)

    described_class.perform_now

    expect(Whoop::Sync).not_to have_received(:call)
  end

  it "syncs the WHOOP connection" do
    connection = create(:connection)
    allow(Whoop::Sync).to receive(:call)

    described_class.perform_now

    expect(Whoop::Sync).to have_received(:call).with(connection)
  end

  it "only touches the WHOOP connection" do
    create(:connection, :google_health)
    allow(Whoop::Sync).to receive(:call)

    described_class.perform_now

    expect(Whoop::Sync).not_to have_received(:call)
  end

  it "swallows auth failures, leaving the connection flagged for reconnecting" do
    connection = create(:connection, :expired)
    stub_request(:post, WhoopApiHelpers::WHOOP_TOKEN_URL)
      .to_return(json_response({ error: "invalid_grant" }, status: 400))

    expect { described_class.perform_now }.not_to raise_error
    expect(connection.reload).to be_needs_reauth
    expect(ImportRun.sole).to be_failed
  end
end
