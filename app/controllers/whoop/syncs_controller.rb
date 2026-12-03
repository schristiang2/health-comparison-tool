module Whoop
  # "Sync now" button: queue a sync instead of waiting for the hourly run.
  class SyncsController < ApplicationController
    # POST /whoop/sync
    def create
      connection = Connection.for(:whoop)

      if connection.nil?
        redirect_back_or_to connections_path, alert: "Connect WHOOP before syncing."
      elsif connection.needs_reauth?
        redirect_back_or_to connections_path, alert: "WHOOP needs to be reconnected before it can sync."
      else
        SyncJob.perform_later
        redirect_back_or_to connections_path, notice: "WHOOP sync started. New data will appear in a minute or two."
      end
    end
  end
end
