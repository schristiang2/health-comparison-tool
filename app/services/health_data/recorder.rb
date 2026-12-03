require "digest"

module HealthData
  # The one write path for every source. Importers and API syncs hand rows to
  # a Recorder; it fingerprints each row, buffers, and bulk-upserts on the
  # fingerprint so re-importing the same export or re-syncing the same days
  # never creates duplicates.
  #
  #   HealthData::Recorder.open(source: "whoop") do |recorder|
  #     recorder.sample(metric: "resting_heart_rate", value: 52, start_at:, end_at:)
  #     recorder.sleep(start_at:, end_at:, deep_minutes: 80, ...)
  #     recorder.workout(activity_type: "running", start_at:, end_at:, ...)
  #   end
  #
  # Each row may pass `external_id:` (an ID the source gives the record). When
  # present it is used for the fingerprint, so an edited record upstream
  # updates in place. Without it, the fingerprint is built from the row's
  # identifying fields.
  class Recorder
    BATCH_SIZE = 1_000

    Result = Struct.new(:seen, :written, keyword_init: true)

    def self.open(source:, batch_size: BATCH_SIZE)
      recorder = new(source:, batch_size:)
      yield recorder
      recorder.flush
      recorder.result
    end

    attr_reader :source

    def initialize(source:, batch_size: BATCH_SIZE)
      @source = source.to_s
      raise ArgumentError, "unknown source #{source.inspect}" unless HealthData::SOURCES.key?(@source)

      @batch_size = batch_size
      @buffers = { MetricSample => [], SleepSession => [], Workout => [] }
      @seen = 0
      @written = 0
    end

    def sample(metric:, value:, start_at:, end_at: start_at, unit: nil, device: nil, external_id: nil, metadata: {})
      metric = metric.to_s
      raise ArgumentError, "unknown metric #{metric.inspect}" unless HealthData::METRICS.key?(metric)

      push MetricSample, {
        metric:, value:, start_at:, end_at:, device:, metadata:,
        unit: unit || HealthData.metric_unit(metric),
        fingerprint: fingerprint("sample", external_id || [ metric, start_at, end_at, device, value ])
      }
    end

    SLEEP_FIELDS = %i[asleep_minutes deep_minutes rem_minutes light_minutes awake_minutes in_bed_minutes
                      efficiency score nap device].freeze

    def sleep(start_at:, end_at:, external_id: nil, metadata: {}, **fields)
      unknown = fields.keys - SLEEP_FIELDS
      raise ArgumentError, "unknown sleep fields #{unknown}" if unknown.any?

      push SleepSession, {
        start_at:, end_at:, metadata:, nap: false,
        **SLEEP_FIELDS.index_with(nil).except(:nap), **fields,
        fingerprint: fingerprint("sleep", external_id || [ start_at, end_at, fields[:device] ])
      }
    end

    WORKOUT_FIELDS = %i[energy_kcal distance_meters average_heart_rate max_heart_rate strain device].freeze

    def workout(activity_type:, start_at:, end_at:, external_id: nil, metadata: {}, **fields)
      unknown = fields.keys - WORKOUT_FIELDS
      raise ArgumentError, "unknown workout fields #{unknown}" if unknown.any?

      push Workout, {
        activity_type: activity_type.to_s, start_at:, end_at:, metadata:,
        **WORKOUT_FIELDS.index_with(nil), **fields,
        fingerprint: fingerprint("workout", external_id || [ activity_type, start_at, end_at, fields[:device] ])
      }
    end

    def flush
      @buffers.each_key { |model| flush_model(model) }
    end

    def result = Result.new(seen: @seen, written: @written)

    private

    def push(model, attrs)
      @seen += 1
      @buffers[model] << attrs.merge(source: @source)
      flush_model(model) if @buffers[model].size >= @batch_size
    end

    def flush_model(model)
      rows = @buffers[model]
      return if rows.empty?

      now = Time.current
      # Last write wins within a batch when two rows share a fingerprint.
      unique = rows.index_by { |r| r[:fingerprint] }.values
      model.upsert_all(
        unique.map { |r| r.merge(created_at: now, updated_at: now) },
        unique_by: :fingerprint,
        update_only: unique.first.keys - %i[fingerprint source created_at]
      )
      @written += unique.size
      rows.clear
    end

    def fingerprint(kind, identity)
      # getutc, not utc: Time#utc converts the caller's object in place.
      parts = Array(identity).map { |v| v.respond_to?(:getutc) ? v.getutc.iso8601(3) : v.to_s }
      Digest::SHA256.hexdigest([ @source, kind, *parts ].join("|"))
    end
  end
end
