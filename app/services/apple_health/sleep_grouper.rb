module AppleHealth
  # Apple Health stores sleep as many short stage segments (Core 23:04-23:41,
  # REM 23:41-23:58, ...). SleepGrouper stitches each source's segments into
  # sessions: segments from the same source that are less than SESSION_GAP
  # apart belong to one session, and a longer gap starts the next one.
  #
  # Sources are never mixed: an iPhone "In Bed" record and the Apple Watch's
  # stages for the same night become two sessions, one per device, which is
  # what the comparison views want.
  class SleepGrouper
    SESSION_GAP = 2 * 3600 # seconds
    NAP_MAX_MINUTES = 180
    DAYTIME_HOURS = (9..19) # local start hour

    ASLEEP_STAGES = %i[deep rem core unspecified].freeze
    DETAILED_STAGES = %i[deep rem core].freeze

    Segment = Data.define(:stage, :start_at, :end_at, :device) do
      def minutes = (end_at - start_at) / 60.0
    end

    class Session < Data.define(:device, :segments)
      def start_at = segments.first.start_at

      def end_at = segments.map(&:end_at).max

      def minutes_in(*stages)
        segments.select { |segment| stages.include?(segment.stage) }.sum(&:minutes).round
      end

      def span_minutes = ((end_at - start_at) / 60.0).round

      def nap?
        span_minutes <= NAP_MAX_MINUTES && DAYTIME_HOURS.cover?(start_at.hour)
      end

      # Keyword arguments for HealthData::Recorder#sleep.
      #
      # Stage minutes are nil when the source never reported stages (older
      # watches and most third-party apps only write "Asleep"), so a missing
      # breakdown is not mistaken for zero deep sleep. In-bed time is Apple's
      # explicit "In Bed" time when present, otherwise the session's span.
      def recorder_attributes
        detailed = segments.any? { |segment| DETAILED_STAGES.include?(segment.stage) }
        asleep = minutes_in(*ASLEEP_STAGES)
        in_bed = segments.any? { |segment| segment.stage == :in_bed } ? minutes_in(:in_bed) : span_minutes

        {
          start_at:, end_at:, device:, nap: nap?,
          deep_minutes: (minutes_in(:deep) if detailed),
          rem_minutes: (minutes_in(:rem) if detailed),
          light_minutes: (minutes_in(:core) if detailed),
          awake_minutes: minutes_in(:awake),
          asleep_minutes: (asleep if asleep.positive?),
          in_bed_minutes: in_bed,
          external_id: [ "apple_health", "sleep", device, start_at.getutc.strftime("%Y-%m-%dT%H:%M:%SZ") ].join("|"),
          metadata: { "segments" => segments.size }
        }
      end
    end

    def initialize
      @segments_by_device = Hash.new { |hash, device| hash[device] = [] }
    end

    def add(stage:, start_at:, end_at:, device:)
      @segments_by_device[device] << Segment.new(stage:, start_at:, end_at:, device:)
    end

    def sessions
      @segments_by_device.flat_map do |device, segments|
        split_into_sessions(segments.sort_by(&:start_at)).map { |group| Session.new(device:, segments: group) }
      end
    end

    private

    def split_into_sessions(sorted_segments)
      groups = []
      latest_end = nil

      sorted_segments.each do |segment|
        groups << [] if latest_end.nil? || segment.start_at - latest_end > SESSION_GAP
        groups.last << segment
        latest_end = [ latest_end, segment.end_at ].compact.max
      end

      groups
    end
  end
end
