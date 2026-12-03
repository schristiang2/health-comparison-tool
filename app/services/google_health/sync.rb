module GoogleHealth
  # Pulls everything new from the Google Health API into Health Comparison Tool.
  #
  #   GoogleHealth::Sync.call(Connection.for(:google_health)) # => ImportRun
  #
  # Each run is recorded as an ImportRun (origin "api_sync"). Expected
  # failures (revoked tokens, unlinked account, API errors) mark the run
  # failed and update the connection's status instead of raising, so the
  # hourly job and the "Sync now" button behave the same way.
  class Sync
    SOURCE = "google_health".freeze

    IMPORTERS = [
      Importers::DailySummaries,
      Importers::DailyRollups,
      Importers::SleepSessions,
      Importers::Exercises
    ].freeze

    def self.call(...) = new(...).call

    def initialize(connection, client: nil, now: Time.current)
      @connection = connection
      @client = client || Client.new(connection)
      @now = now
    end

    def call
      run = ImportRun.create!(source: SOURCE, origin: "api_sync")
      run.start!

      result = HealthData::Recorder.open(source: SOURCE) do |recorder|
        IMPORTERS.each do |importer|
          importer.call(client: @client, recorder:, window:, granted_scopes:)
        end
      end

      @connection.update!(last_synced_at: @now, status: :connected, last_error: nil)
      run.succeed!(records_seen: result.seen, records_imported: result.written)
      run
    rescue GoogleHealth::Error => e
      record_failure(run, e)
      run
    rescue StandardError => e
      # Unexpected (a bug or a response shape we don't handle): close the run
      # and let the job's retries surface it.
      run&.fail!(e)
      raise
    end

    private

    def window = @window ||= SyncWindow.for(@connection, now: @now)

    # Connections saved before scopes were tracked are treated as fully granted.
    def granted_scopes
      @granted_scopes ||= @connection.scopes.present? ? Scopes.granted(@connection.scopes) : Scopes::REQUESTED
    end

    def record_failure(run, error)
      status = error.is_a?(AuthError) ? :needs_reauth : :error
      @connection.update!(status:, last_error: error.message)
      run.fail!(error)
      Rails.logger.warn("[GoogleHealth::Sync] #{error.class}: #{error.message}")
    end
  end
end
