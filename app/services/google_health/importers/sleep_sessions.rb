module GoogleHealth
  module Importers
    # Sleep sessions (nights and naps) with stage totals.
    #
    # Uses dataPoints:reconcile, which merges overlapping logs from several
    # sources into one stream, filtered on the session's civil end time (sleep
    # can't be filtered on start time). Pages hold at most 25 sessions.
    # https://developers.google.com/health/data-types/sleep
    # https://developers.google.com/health/reference/rest/v4/users.dataTypes.dataPoints (Sleep)
    class SleepSessions < Base
      DATA_TYPE = "sleep".freeze
      PAGE_SIZE = 25

      # STAGES logs use LIGHT/DEEP/REM/AWAKE. CLASSIC logs (older devices, or
      # when staging fails) use ASLEEP/RESTLESS/AWAKE and have no stage split.
      STAGE_COLUMNS = { "DEEP" => :deep_minutes, "LIGHT" => :light_minutes, "REM" => :rem_minutes }.freeze

      def call
        return unless granted?(Scopes::SLEEP)

        filter = %(sleep.interval.civil_end_time >= "#{civil_time(window.start_date)}" AND ) +
                 %(sleep.interval.civil_end_time < "#{civil_time(window.end_date)}")

        client.reconcile(DATA_TYPE, filter:, page_size: PAGE_SIZE).each do |point|
          record(point["dataPointName"], point.fetch("sleep", {}))
        end
      end

      private

      def record(external_id, sleep)
        start_at = parse_time(sleep.dig("interval", "startTime"))
        end_at = parse_time(sleep.dig("interval", "endTime"))
        return if start_at.nil? || end_at.nil?

        summary = sleep.fetch("summary", {})
        metadata = sleep.fetch("metadata", {})
        stage_minutes = stage_minutes(sleep, summary)
        asleep = number(summary["minutesAsleep"])&.to_i
        in_bed = ((end_at - start_at) / 60).round

        recorder.sleep(
          start_at:, end_at:, external_id: external_id.presence,
          asleep_minutes: asleep,
          deep_minutes: stage_minutes["DEEP"],
          light_minutes: stage_minutes["LIGHT"],
          rem_minutes: stage_minutes["REM"],
          awake_minutes: stage_minutes["AWAKE"] || number(summary["minutesAwake"])&.to_i,
          in_bed_minutes: in_bed,
          efficiency: efficiency(asleep, in_bed),
          nap: metadata["nap"] == true,
          metadata: {
            "sleep_type" => sleep["type"],
            "main_sleep" => metadata["mainSleep"],
            "stages_status" => metadata["stagesStatus"],
            "minutes_to_fall_asleep" => number(summary["minutesToFallAsleep"])&.to_i
          }.compact
        )
      end

      # Minutes per stage type, from the API's summary when present, else
      # summed from the stage segments themselves.
      def stage_minutes(sleep, summary)
        totals = Array(summary["stagesSummary"]).to_h { |stage| [ stage["type"], number(stage["minutes"]).to_i ] }
        return totals if totals.any?

        Array(sleep["stages"]).each_with_object({}) do |stage, sums|
          started = parse_time(stage["startTime"])
          ended = parse_time(stage["endTime"])
          next unless started && ended

          sums[stage["type"]] = sums.fetch(stage["type"], 0) + ((ended - started) / 60).round
        end
      end

      # The sleep guide defines efficiency as round(minutes asleep / minutes
      # in bed * 100). Minutes in bed is taken as the session's duration.
      def efficiency(asleep, in_bed)
        return if asleep.nil? || in_bed.zero?

        (asleep * 100.0 / in_bed).round
      end
    end
  end
end
