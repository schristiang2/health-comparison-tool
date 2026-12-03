module AppleHealth
  # Imports an Apple Health export.xml / export.zip into the shared tables
  # through HealthData::Recorder.
  #
  #   result = AppleHealth::Importer.new("export.zip", since: Date.new(2026, 1, 1)).call
  #   result.seen     # Record and Workout elements read
  #   result.imported # elements that were stored or rolled into a stored row
  #   result.skipped  # unknown types, unusable values, or older than `since`
  #
  # What gets stored, per AppleHealth::Mapping:
  #   * point readings (resting HR, HRV, respiratory rate, SpO2, VO2 max) as-is
  #   * steps and active energy as daily totals per device
  #   * heart rate as hourly averages per device (with min/max/count in the
  #     metadata). A watch writes a reading every few seconds during workouts
  #     and every few minutes otherwise: millions of rows a year that no
  #     comparison view needs. Pass `heart_rate: :skip` to leave it out.
  #   * sleep segments grouped into nights and naps (see SleepGrouper)
  #   * workouts, with energy and distance normalized to kcal and meters
  #
  # `since:` (a Date) skips anything that started on an earlier local day.
  # Sleep is filtered by the session's start, so a night is never cut in half.
  class Importer
    SOURCE = "apple_health".freeze
    PROGRESS_INTERVAL = 50_000
    HEART_RATE_MODES = %i[hourly skip].freeze

    Result = Data.define(:seen, :imported, :skipped, :rows_written) do
      def to_counts = { records_seen: seen, records_imported: imported, records_skipped: skipped }
    end

    def initialize(path, since: nil, heart_rate: :hourly, on_progress: nil, progress_interval: PROGRESS_INTERVAL)
      raise ArgumentError, "heart_rate must be one of #{HEART_RATE_MODES}" unless HEART_RATE_MODES.include?(heart_rate)

      @reader = ExportReader.new(path)
      @since = since&.to_date
      @heart_rate = heart_rate
      @on_progress = on_progress
      @progress_interval = progress_interval
    end

    def call
      reset_state
      recorded = HealthData::Recorder.open(source: SOURCE) do |recorder|
        @recorder = recorder
        @reader.each { |entry| import_entry(entry) }
        record_aggregates
        record_sleep_sessions
      end
      result(recorded.written)
    end

    private

    def reset_state
      @seen = @imported = @skipped = 0
      @aggregators = {}
      @sleep = SleepGrouper.new
    end

    def import_entry(entry)
      @seen += 1
      outcome = entry.is_a?(ExportWorkout) ? import_workout(entry) : import_record(entry)
      tally(outcome)
      report_progress if (@seen % @progress_interval).zero?
    end

    # Each import_* method returns :imported, :skipped, or :deferred (sleep
    # segments, which are tallied once they are grouped into sessions).
    def tally(outcome, count = 1)
      case outcome
      when :imported then @imported += count
      when :skipped then @skipped += count
      end
    end

    def import_record(record)
      return :skipped unless record.start_at && record.end_at
      return import_sleep_segment(record) if Mapping.sleep?(record.type)

      rule = Mapping.quantity_rule(record.type)
      return :skipped if rule.nil? || before_cutoff?(record.start_at)
      return :skipped if rule.aggregation == :hourly_mean && @heart_rate == :skip

      value = Units.public_send(rule.conversion, record.numeric_value, record.unit)
      return :skipped if value.nil?

      if rule.aggregation == :none
        @recorder.sample(metric: rule.metric, value:, start_at: record.start_at, end_at: record.end_at,
                         device: record.source_name)
      else
        aggregator_for(rule).add(value:, at: record.start_at, device: record.source_name)
      end
      :imported
    end

    def import_sleep_segment(record)
      stage = Mapping.sleep_stage(record.value)
      return :skipped unless stage

      @sleep.add(stage:, start_at: record.start_at, end_at: record.end_at, device: record.source_name)
      :deferred
    end

    def import_workout(workout)
      return :skipped unless workout.start_at && workout.end_at
      return :skipped if before_cutoff?(workout.start_at)

      @recorder.workout(
        activity_type: Mapping.activity_type(workout.activity_type),
        start_at: workout.start_at,
        end_at: workout.end_at,
        device: workout.source_name,
        energy_kcal: convert(workout.energy, :kilocalories),
        distance_meters: convert(workout.distance, :meters),
        average_heart_rate: workout.heart_rate&.average,
        max_heart_rate: workout.heart_rate&.maximum,
        metadata: {
          "apple_activity_type" => workout.activity_type,
          "duration_minutes" => convert(workout.duration, :minutes)
        }.compact
      )
      :imported
    end

    def aggregator_for(rule)
      @aggregators[rule.metric] ||= SampleAggregator.new(
        metric: rule.metric,
        period: rule.aggregation == :hourly_mean ? :hour : :day,
        statistic: rule.aggregation == :hourly_mean ? :mean : :sum
      )
    end

    def record_aggregates
      @aggregators.each_value do |aggregator|
        aggregator.each_sample { |attributes| @recorder.sample(**attributes) }
      end
    end

    def record_sleep_sessions
      @sleep.sessions.each do |session|
        if before_cutoff?(session.start_at)
          tally(:skipped, session.segments.size)
        else
          @recorder.sleep(**session.recorder_attributes)
          tally(:imported, session.segments.size)
        end
      end
    end

    def convert(quantity, unit_method)
      Units.public_send(unit_method, quantity.value, quantity.unit) if quantity
    end

    def before_cutoff?(time) = @since && time.to_date < @since

    def report_progress
      @on_progress&.call(result(@recorder.result.written))
    end

    def result(rows_written)
      Result.new(seen: @seen, imported: @imported, skipped: @skipped, rows_written:)
    end
  end
end
