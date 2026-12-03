module GoogleHealth
  module Importers
    # Steps, active energy and heart rate are high-frequency streams (steps
    # per minute, heart rate per second), so they are fetched as per-day
    # aggregates with dailyRollUp rather than as raw points.
    #
    # Heart rate: the raw `heart-rate` stream has 1-second resolution (tens of
    # thousands of points a day), so Health Comparison Tool stores the daily average
    # as `heart_rate`, with that day's min and max in metadata. That keeps it
    # comparable with the other sources' daily views.
    #
    # https://developers.google.com/health/reference/rest/v4/users.dataTypes.dataPoints/dailyRollUp
    #   StepsRollupValue.countSum                 (int64 string)
    #   ActiveEnergyBurnedRollupValue.kcalSum     (kcal)
    #   HeartRateRollupValue.beatsPerMinuteAvg/Min/Max
    class DailyRollups < Base
      Rollup = Data.define(:data_type, :metric, :value_field, :max_days, :scope, :metadata_fields)

      ROLLUPS = [
        Rollup.new(DataType.new("steps"), "steps", "countSum", 90, Scopes::ACTIVITY_AND_FITNESS, {}),
        Rollup.new(DataType.new("active-energy-burned"), "active_energy", "kcalSum", 90,
                   Scopes::ACTIVITY_AND_FITNESS, {}),
        # heart-rate rollups are limited to a 14-day range.
        Rollup.new(DataType.new("heart-rate"), "heart_rate", "beatsPerMinuteAvg", 14, Scopes::HEALTH_METRICS,
                   { "min_bpm" => "beatsPerMinuteMin", "max_bpm" => "beatsPerMinuteMax" })
      ].freeze

      def call
        ROLLUPS.each { |rollup| import(rollup) if granted?(rollup.scope) }
      end

      private

      def import(rollup)
        window.date_chunks(rollup.max_days).each do |start_date, end_date|
          client.daily_roll_up(rollup.data_type.id, start_date:, end_date:).each do |point|
            record(rollup, point)
          end
        end
      end

      def record(rollup, point)
        values = point[rollup.data_type.json_key]
        # Unset means no data that day (not worn); a set zero is a true zero.
        # https://developers.google.com/health/data-presence-and-true-zeros
        return if values.nil?

        value = number(values[rollup.value_field])
        date = CivilDate.parse(point.dig("civilStartTime", "date"))
        return if value.nil? || date.nil?

        start_at, end_at = CivilDate.day_bounds(date)
        recorder.sample(
          metric: rollup.metric, value:, start_at:, end_at:,
          external_id: "#{rollup.data_type}:daily:#{date.iso8601}",
          metadata: { "aggregation" => "daily", **rollup.metadata_fields.transform_values { |key| number(values[key]) }.compact }
        )
      end
    end
  end
end
