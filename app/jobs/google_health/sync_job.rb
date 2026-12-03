module GoogleHealth
  # Hourly (config/schedule.yml) and on-demand sync. Does nothing until
  # Google Health is connected, or while the user has to reconnect.
  # GoogleHealth::Sync records its own failures, so the only errors that
  # escape here are unexpected ones, which Sidekiq retries.
  class SyncJob < ApplicationJob
    queue_as :default

    def perform
      connection = Connection.for(:google_health)
      return if connection.nil? || connection.needs_reauth?

      Sync.call(connection)
    end
  end
end
