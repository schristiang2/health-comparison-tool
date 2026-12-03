module GoogleHealth
  # The time range one sync asks the API for: 90 days back on the first sync,
  # then from the last sync minus a 3-day overlap, because Fitbit devices can
  # upload late and daily summaries (HRV, resting heart rate) are finalized
  # after the fact. Overlapping is safe because the Recorder upserts.
  class SyncWindow < Data.define(:starts_at, :ends_at)
    FIRST_SYNC_LOOKBACK = 90.days
    OVERLAP = 3.days

    def self.for(connection, now: Time.current)
      starts_at = connection.last_synced_at ? connection.last_synced_at - OVERLAP : now - FIRST_SYNC_LOOKBACK
      new(starts_at: starts_at.in_time_zone, ends_at: now.in_time_zone)
    end

    def start_date = starts_at.to_date

    # Exclusive, so today's partial data is included.
    def end_date = ends_at.to_date + 1

    # [start, end) date ranges no longer than `max_days`, for endpoints that
    # cap the range (dailyRollUp allows 14 days for heart-rate, 90 for steps).
    def date_chunks(max_days)
      (start_date...end_date).each_slice(max_days).map { |days| [ days.first, days.last + 1 ] }
    end
  end
end
