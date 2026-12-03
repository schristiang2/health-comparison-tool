module Whoop
  module Mappers
    # GET /v2/activity/sleep, one SleepSession per WHOOP sleep or nap.
    # https://developer.whoop.com/docs/developing/user-data/sleep
    #
    # Stage totals arrive in milliseconds (`*_milli`) and are stored as whole
    # minutes. WHOOP's "slow wave sleep" is deep sleep. Asleep minutes are
    # light + slow wave + REM, summed before rounding.
    # score: sleep_performance_percentage, the headline WHOOP sleep score.
    # efficiency: sleep_efficiency_percentage.
    # The night's average respiratory rate is also written as a sample.
    #
    # It also remembers when every sleep ended (scored or not) so recoveries
    # can be timestamped at wake-up; see Mappers::Recovery.
    class Sleep < Base
      attr_reader :wake_times

      def initialize(recorder)
        super(recorder)
        @wake_times = {}
      end

      def call(sleep)
        wake_times[sleep["id"]] = time(sleep["end"])
        super
      end

      private

      def record!(sleep)
        score = sleep["score"]
        external_id = sleep["id"]
        stages = score["stage_summary"] || {}
        start_at = time(sleep["start"])
        end_at = time(sleep["end"])
        asleep_milli = stages.values_at(
          "total_light_sleep_time_milli", "total_slow_wave_sleep_time_milli", "total_rem_sleep_time_milli"
        ).compact.sum

        recorder.sleep(
          start_at: start_at,
          end_at: end_at,
          external_id: external_id,
          nap: sleep["nap"] == true,
          asleep_minutes: minutes(asleep_milli),
          light_minutes: minutes(stages["total_light_sleep_time_milli"]),
          deep_minutes: minutes(stages["total_slow_wave_sleep_time_milli"]),
          rem_minutes: minutes(stages["total_rem_sleep_time_milli"]),
          awake_minutes: minutes(stages["total_awake_time_milli"]),
          in_bed_minutes: minutes(stages["total_in_bed_time_milli"]),
          efficiency: score["sleep_efficiency_percentage"],
          score: score["sleep_performance_percentage"],
          metadata: {
            cycle_id: sleep["cycle_id"],
            timezone_offset: sleep["timezone_offset"],
            sleep_consistency_percentage: score["sleep_consistency_percentage"],
            no_data_minutes: minutes(stages["total_no_data_time_milli"]),
            sleep_cycle_count: stages["sleep_cycle_count"],
            disturbance_count: stages["disturbance_count"]
          }.compact
        )

        return if score["respiratory_rate"].nil?

        recorder.sample(
          metric: "respiratory_rate", value: score["respiratory_rate"], start_at: start_at, end_at: end_at,
          external_id: "sleep-#{external_id}/respiratory_rate", metadata: { nap: sleep["nap"] == true }
        )
      end
    end
  end
end
