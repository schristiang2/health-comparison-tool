module Whoop
  # Runs hourly from config/schedule.yml and after a new connection.
  # Does nothing until WHOOP is connected, or while it needs reconnecting.
  # A failed sync isn't retried here: the next scheduled run picks up the
  # same window.
  class SyncJob < ApplicationJob
    queue_as :default

    def perform
      connection = Connection.for(:whoop)
      return if connection.nil? || connection.needs_reauth?

      Sync.call(connection)
    rescue Client::AuthError => e
      # The connection is now needs_reauth and shows a reconnect prompt.
      # Retrying can't help until the user reconnects.
      Rails.logger.warn("[Whoop::SyncJob] #{e.message}")
    end
  end
end
