require "rails_helper"

RSpec.describe "Sources page" do
  it "shows every source as not connected when nothing is set up" do
    get connections_path

    expect(response).to have_http_status(:ok)
    body = response.body
    expect(body).to include("Apple Health", "WHOOP", "Fitbit (Google Health)")
    expect(body).to include(%(href="#{whoop_connect_path}"), %(href="#{google_health_connect_path}"))
    expect(body).to include(%(href="#{new_import_path}"))
    expect(body).to include(Rails.configuration.x.apple_health_drop_dir.to_s)
    expect(body).to include("No imports yet")
  end

  it "offers sync and disconnect for a connected source" do
    Connection.create!(provider: "whoop", status: "connected", access_token: "token", last_synced_at: 2.hours.ago)

    get connections_path

    body = response.body
    expect(body).to include("Connected", "about 2 hours ago")
    expect(body).to include(%(action="#{whoop_sync_path}"))
    expect(body).to include(%(action="#{whoop_disconnect_path}"))
    expect(body).to include(%(name="_method" value="delete"))
    expect(body).to include("data-turbo-confirm")
  end

  it "asks to reconnect when access has lapsed and shows the last error" do
    Connection.create!(provider: "google_health", status: "needs_reauth", last_error: "invalid_grant: token revoked")

    get connections_path

    body = response.body
    expect(body).to include("Needs reconnecting", "Reconnect", "invalid_grant: token revoked")
    expect(body).not_to include(%(action="#{google_health_sync_path}"))
  end

  it "shows recent import runs for each source" do
    ImportRun.create!(source: "apple_health", origin: "upload", status: "succeeded", filename: "export.zip",
                      records_imported: 1_234, started_at: 1.day.ago, finished_at: 1.day.ago)
    ImportRun.create!(source: "whoop", origin: "api_sync", status: "failed", error_message: "WHOOP returned 503",
                      started_at: 1.hour.ago, finished_at: 1.hour.ago)

    get connections_path

    body = response.body
    expect(body).to include("export.zip", "1,234 imported")
    expect(body).to include("Api sync", "WHOOP returned 503")
  end
end
