module GoogleHealth
  module Importers
    # Daily records Google Health computes once per day (mostly from the main
    # sleep): resting heart rate, HRV, SpO2, respiratory rate, VO2 max.
    # Each becomes one MetricSample spanning that civil day.
    #
    # Shapes: https://developers.google.com/health/reference/rest/v4/users.dataTypes.dataPoints
    #   DailyRestingHeartRate.beatsPerMinute                         (int64 string, bpm)
    #   DailyHeartRateVariability.averageHeartRateVariabilityMilliseconds (RMSSD, ms)
    #   DailyOxygenSaturation.averagePercentage                      (0-100)
    #   DailyRespiratoryRate.breathsPerMinute
    #   DailyVO2Max.vo2Max                                           (mL/kg/min)
    class DailySummaries < Base
      Summary = Data.define(:data_type, :metric, :value_field, :scope, :metadata_fields)

      SUMMARIES = [
        Summary.new(DataType.new("daily-resting-heart-rate"), "resting_heart_rate", "beatsPerMinute",
                    Scopes::HEALTH_METRICS, {}),
        # Fitbit's HRV is RMSSD, so it lands in hrv_rmssd next to WHOOP's.
        Summary.new(DataType.new("daily-heart-rate-variability"), "hrv_rmssd", "averageHeartRateVariabilityMilliseconds",
                    Scopes::HEALTH_METRICS, { "deep_sleep_rmssd_ms" => "deepSleepRootMeanSquareOfSuccessiveDifferencesMilliseconds" }),
        Summary.new(DataType.new("daily-oxygen-saturation"), "oxygen_saturation", "averagePercentage",
                    Scopes::HEALTH_METRICS, { "lower_bound" => "lowerBoundPercentage", "upper_bound" => "upperBoundPercentage" }),
        Summary.new(DataType.new("daily-respiratory-rate"), "respiratory_rate", "breathsPerMinute",
                    Scopes::HEALTH_METRICS, {}),
        # VO2 max sits under activity_and_fitness, not health metrics.
        Summary.new(DataType.new("daily-vo2-max"), "vo2_max", "vo2Max",
                    Scopes::ACTIVITY_AND_FITNESS, { "estimated" => "estimated", "cardio_fitness_level" => "cardioFitnessLevel" })
      ].freeze

      def call
        SUMMARIES.each { |summary| import(summary) if granted?(summary.scope) }
      end

      private

      def import(summary)
        field = summary.data_type.filter_field
        filter = %(#{field}.date >= "#{window.start_date.iso8601}" AND #{field}.date < "#{window.end_date.iso8601}")

        client.reconcile(summary.data_type.id, filter:).each do |point|
          record(summary, point.fetch(summary.data_type.json_key, {}))
        end
      end

      def record(summary, values)
        date = CivilDate.parse(values["date"])
        value = number(values[summary.value_field])
        return if date.nil? || value.nil?

        start_at, end_at = CivilDate.day_bounds(date)
        recorder.sample(
          metric: summary.metric, value:, start_at:, end_at:,
          # One value per day, keyed by date so a recomputed day updates in place.
          external_id: "#{summary.data_type}:#{date.iso8601}",
          metadata: summary.metadata_fields.transform_values { |key| values[key] }.compact
        )
      end
    end
  end
end
