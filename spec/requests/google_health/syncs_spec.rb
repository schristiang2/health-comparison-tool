require "rails_helper"

RSpec.describe "Google Health sync" do
  describe "POST /google_health/sync" do
    it "enqueues a sync for a connected account" do
      create_google_health_connection

      expect { post google_health_sync_path }.to have_enqueued_job(GoogleHealth::SyncJob)
      expect(response).to redirect_to(connections_path)
      expect(flash[:notice]).to eq("Google Health sync started.")
    end

    it "asks the user to connect first" do
      expect { post google_health_sync_path }.not_to have_enqueued_job(GoogleHealth::SyncJob)
      expect(flash[:alert]).to eq("Connect Google Health before syncing.")
    end

    it "asks the user to reconnect when access has expired" do
      create_google_health_connection(status: :needs_reauth)

      expect { post google_health_sync_path }.not_to have_enqueued_job(GoogleHealth::SyncJob)
      expect(flash[:alert]).to match(/Connect again/)
    end
  end
end
