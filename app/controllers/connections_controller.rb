# The Sources page: one card per data source with its connection state,
# import history and the actions available for it.
class ConnectionsController < ApplicationController
  RECENT_RUNS = 5

  def index
    @connections = Connection.where(provider: Connection::PROVIDERS).index_by(&:provider)
    @recent_runs = HealthData::SOURCES.keys.index_with do |source|
      ImportRun.where(source:).recent.limit(RECENT_RUNS).to_a
    end
    @apple_health_drop_dir = Rails.configuration.x.apple_health_drop_dir
  end
end
