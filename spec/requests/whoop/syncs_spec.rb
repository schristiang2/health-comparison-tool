require "rails_helper"

RSpec.describe "WHOOP syncs" do
  describe "POST /whoop/sync" do
    it "queues a sync and redirects back" do
      create(:connection)

      expect {
        post whoop_sync_path, headers: { "HTTP_REFERER" => "http://www.example.com/compare/resting_heart_rate" }
      }.to have_enqueued_job(Whoop::SyncJob)

      expect(response).to redirect_to("http://www.example.com/compare/resting_heart_rate")
      expect(flash[:notice]).to include("sync started")
    end

    it "falls back to the connections page without a referer" do
      create(:connection)

      post whoop_sync_path

      expect(response).to redirect_to(connections_path)
    end

    it "asks to connect first when WHOOP isn't connected" do
      expect { post whoop_sync_path }.not_to have_enqueued_job(Whoop::SyncJob)
      expect(flash[:alert]).to include("Connect WHOOP")
    end

    it "asks to reconnect when the connection needs re-authorization" do
      create(:connection, :needs_reauth)

      expect { post whoop_sync_path }.not_to have_enqueued_job(Whoop::SyncJob)
      expect(flash[:alert]).to include("reconnected")
    end
  end
end
