module GoogleHealth
  # "Sync now" button. The sync itself runs in the background.
  class SyncsController < ApplicationController
    # POST /google_health/sync
    def create
      connection = Connection.for(:google_health)

      if connection.nil?
        redirect_to connections_path, alert: "Connect Google Health before syncing."
      elsif connection.needs_reauth?
        redirect_to connections_path, alert: "Google Health access has expired. Connect again to resume syncing."
      else
        SyncJob.perform_later
        redirect_to connections_path, notice: "Google Health sync started."
      end
    end
  end
end
