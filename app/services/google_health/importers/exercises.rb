module GoogleHealth
  module Importers
    # Exercise sessions become Workouts. Units are converted to the app's:
    # distance arrives in millimeters, energy in kcal, heart rate in bpm.
    #
    # The workouts guide documents only civil_start_time as a filter for
    # exercise. Pages hold at most 25 sessions.
    # https://developers.google.com/health/data-types/workouts
    # https://developers.google.com/health/reference/rest/v4/users.dataTypes.dataPoints (Exercise, MetricsSummary)
    class Exercises < Base
      DATA_TYPE = "exercise".freeze
      PAGE_SIZE = 25
      MILLIMETERS_PER_METER = 1000.0

      def call
        return unless granted?(Scopes::ACTIVITY_AND_FITNESS)

        filter = %(exercise.interval.civil_start_time >= "#{civil_time(window.start_date)}" AND ) +
                 %(exercise.interval.civil_start_time < "#{civil_time(window.end_date)}")

        client.reconcile(DATA_TYPE, filter:, page_size: PAGE_SIZE).each do |point|
          record(point["dataPointName"], point.fetch("exercise", {}))
        end
      end

      private

      def record(external_id, exercise)
        start_at = parse_time(exercise.dig("interval", "startTime"))
        end_at = parse_time(exercise.dig("interval", "endTime"))
        return if start_at.nil? || end_at.nil?

        metrics = exercise.fetch("metricsSummary", {})
        recorder.workout(
          # RUNNING -> "running", STRENGTH_TRAINING -> "strength_training"
          activity_type: exercise["exerciseType"].presence&.downcase || "other",
          start_at:, end_at:, external_id: external_id.presence,
          energy_kcal: number(metrics["caloriesKcal"]),
          distance_meters: millimeters_to_meters(metrics["distanceMillimeters"]),
          average_heart_rate: number(metrics["averageHeartRateBeatsPerMinute"]),
          metadata: {
            "display_name" => exercise["displayName"],
            "active_duration_seconds" => number(exercise["activeDuration"].to_s.delete_suffix("s").presence),
            "steps" => number(metrics["steps"])&.to_i,
            "elevation_gain_meters" => millimeters_to_meters(metrics["elevationGainMillimeters"]),
            "active_zone_minutes" => number(metrics["activeZoneMinutes"])&.to_i
          }.compact
        )
      end

      def millimeters_to_meters(value)
        millimeters = number(value)
        millimeters && (millimeters / MILLIMETERS_PER_METER).round(2)
      end
    end
  end
end
