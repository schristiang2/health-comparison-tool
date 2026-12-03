module AppleHealth
  # Rolls many small Apple Health readings into one value per device per
  # local day or hour, e.g. hundreds of step fragments into a daily total.
  #
  #   steps = SampleAggregator.new(metric: "steps", period: :day, statistic: :sum)
  #   steps.add(value: 120, at: record.start_at, device: "Apple Watch")
  #   steps.each_sample { |attributes| recorder.sample(**attributes) }
  #
  # Buckets use the UTC offset of the readings, so a day is the wearer's
  # local day. Each bucket gets a stable external_id, so a later export that
  # adds more readings to the same day updates that row instead of adding one.
  class SampleAggregator
    PERIODS = { day: 86_400, hour: 3_600 }.freeze
    STATISTICS = %i[sum mean].freeze

    Bucket = Struct.new(:start_at, :sum, :count, :min, :max)

    def initialize(metric:, period:, statistic:)
      raise ArgumentError, "unknown period #{period.inspect}" unless PERIODS.key?(period)
      raise ArgumentError, "unknown statistic #{statistic.inspect}" unless STATISTICS.include?(statistic)

      @metric = metric
      @period = period
      @statistic = statistic
      @buckets = {}
    end

    def add(value:, at:, device:)
      start_at = bucket_start(at)
      bucket = @buckets[[ device, bucket_label(start_at) ]] ||= Bucket.new(start_at, 0.0, 0, value, value)
      bucket.sum += value
      bucket.count += 1
      bucket.min = value if value < bucket.min
      bucket.max = value if value > bucket.max
    end

    def size = @buckets.size

    def each_sample
      return enum_for(:each_sample) unless block_given?

      @buckets.each do |(device, label), bucket|
        yield(
          metric: @metric,
          value: value_of(bucket),
          start_at: bucket.start_at,
          end_at: bucket.start_at + PERIODS.fetch(@period),
          device:,
          external_id: [ "apple_health", @metric, @period, device, label ].join("|"),
          metadata: metadata_of(bucket)
        )
      end
    end

    private

    def bucket_start(time)
      hour = @period == :hour ? time.hour : 0
      Time.new(time.year, time.month, time.day, hour, 0, 0, time.utc_offset)
    end

    def bucket_label(start_at)
      start_at.strftime(@period == :hour ? "%Y-%m-%dT%H" : "%Y-%m-%d")
    end

    def value_of(bucket)
      @statistic == :sum ? bucket.sum.round(4) : (bucket.sum / bucket.count).round(2)
    end

    def metadata_of(bucket)
      base = { "readings" => bucket.count }
      @statistic == :mean ? base.merge("min" => bucket.min, "max" => bucket.max) : base
    end
  end
end
