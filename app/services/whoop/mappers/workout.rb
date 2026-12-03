module Whoop
  module Mappers
    # GET /v2/activity/workout, one Workout per WHOOP activity.
    # https://developer.whoop.com/docs/developing/user-data/workout
    #
    # - activity_type is sport_name in snake_case ("Functional Fitness" =>
    #   "functional_fitness"). sport_id is deprecated in v2, so it only goes
    #   into metadata when present.
    # - kilojoule => energy_kcal (1 kcal = 4.184 kJ).
    # - distance_meter is optional (absent for e.g. strength training).
    # - Heart-rate zone durations are kept in metadata as minutes.
    class Workout < Base
      ZONES = %w[zero one two three four five].freeze

      private

      def record!(workout)
        score = workout["score"]

        recorder.workout(
          activity_type: activity_type(workout["sport_name"]),
          start_at: time(workout["start"]),
          end_at: time(workout["end"]),
          external_id: workout["id"],
          energy_kcal: kilocalories(score["kilojoule"]),
          distance_meters: score["distance_meter"],
          average_heart_rate: score["average_heart_rate"],
          max_heart_rate: score["max_heart_rate"],
          strain: score["strain"],
          metadata: {
            sport_name: workout["sport_name"],
            sport_id: workout["sport_id"],
            timezone_offset: workout["timezone_offset"],
            kilojoule: score["kilojoule"],
            percent_recorded: score["percent_recorded"],
            altitude_gain_meter: score["altitude_gain_meter"],
            altitude_change_meter: score["altitude_change_meter"],
            zone_minutes: zone_minutes(score["zone_durations"])
          }.compact
        )
      end

      def activity_type(sport_name)
        sport_name.to_s.parameterize(separator: "_").presence || "other"
      end

      def zone_minutes(durations)
        return if durations.blank?

        ZONES.to_h { |zone| [ zone, minutes(durations["zone_#{zone}_milli"]) ] }.compact
      end
    end
  end
end
