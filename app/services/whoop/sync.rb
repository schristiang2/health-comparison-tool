module Whoop
  # Pulls WHOOP sleep, recovery, cycles and workouts into the shared tables
  # and records the run as an ImportRun.
  #
  #   Whoop::Sync.call(Connection.for(:whoop))
  #
  # Window: from 3 days before the last successful sync (WHOOP scores some
  # records hours after they happen, and PENDING_SCORE records need another
  # look) or 90 days back on the first sync, up to now. Every row carries a
  # WHOOP id as its external_id, so re-reading the overlap updates rows in
  # place instead of duplicating them.
  class Sync
    SOURCE = "whoop".freeze
    OVERLAP = 3.days
    INITIAL_LOOKBACK = 90.days

    # Sleep goes first: recoveries are timestamped with their sleep's wake time.
    SLEEP_PATH = "v2/activity/sleep".freeze
    RECOVERY_PATH = "v2/recovery".freeze
    CYCLE_PATH = "v2/cycle".freeze
    WORKOUT_PATH = "v2/activity/workout".freeze

    def self.call(connection, **options)
      new(connection, **options).call
    end

    def initialize(connection, client: Client.new(connection), now: Time.current)
      @connection = connection
      @client = client
      @now = now
      @counts = { records_seen: 0, records_imported: 0, records_skipped: 0 }
    end

    def call
      import_run = ImportRun.create!(source: SOURCE, origin: "api_sync")
      import_run.start!

      HealthData::Recorder.open(source: SOURCE) do |recorder|
        sleep_mapper = Mappers::Sleep.new(recorder)
        import(SLEEP_PATH, sleep_mapper)
        import(RECOVERY_PATH, Mappers::Recovery.new(recorder, wake_times: sleep_mapper.wake_times))
        import(CYCLE_PATH, Mappers::Cycle.new(recorder, now: @now))
        import(WORKOUT_PATH, Mappers::Workout.new(recorder))
      end

      @connection.update!(last_synced_at: @now, last_error: nil)
      import_run.succeed!(@counts)
      import_run
    rescue StandardError => e
      import_run&.fail!(e)
      # AuthError has already flagged the connection; keep that message.
      @connection.update!(last_error: e.message) unless e.is_a?(Client::AuthError)
      raise
    end

    def window
      from = @connection.last_synced_at ? @connection.last_synced_at - OVERLAP : @now - INITIAL_LOOKBACK
      from..@now
    end

    private

    def import(path, mapper)
      @client.each_record(path, start: window.begin, end: window.end) do |record|
        @counts[:records_seen] += 1
        @counts[mapper.call(record) ? :records_imported : :records_skipped] += 1
      end
    end
  end
end
