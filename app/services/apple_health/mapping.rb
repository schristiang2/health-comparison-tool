module AppleHealth
  # The one place that says how Apple Health's HealthKit identifiers map onto
  # the shared HealthData vocabulary.
  #
  # Each quantity rule names:
  #   metric      - the HealthData::METRICS key the value is stored under
  #   aggregation - :none          one MetricSample per Apple record
  #                 :daily_sum     summed per device per local day (steps and
  #                                energy arrive as thousands of tiny fragments)
  #                 :hourly_mean   averaged per device per local hour (raw heart
  #                                rate is millions of rows; see Importer)
  #   conversion  - an AppleHealth::Units method that normalizes the value
  module Mapping
    Rule = Data.define(:metric, :aggregation, :conversion)

    QUANTITIES = {
      "HKQuantityTypeIdentifierRestingHeartRate" => Rule.new("resting_heart_rate", :none, :identity),
      "HKQuantityTypeIdentifierHeartRate" => Rule.new("heart_rate", :hourly_mean, :identity),
      "HKQuantityTypeIdentifierHeartRateVariabilitySDNN" => Rule.new("hrv_sdnn", :none, :identity),
      "HKQuantityTypeIdentifierRespiratoryRate" => Rule.new("respiratory_rate", :none, :identity),
      "HKQuantityTypeIdentifierOxygenSaturation" => Rule.new("oxygen_saturation", :none, :percent),
      "HKQuantityTypeIdentifierStepCount" => Rule.new("steps", :daily_sum, :identity),
      "HKQuantityTypeIdentifierActiveEnergyBurned" => Rule.new("active_energy", :daily_sum, :kilocalories),
      "HKQuantityTypeIdentifierVO2Max" => Rule.new("vo2_max", :none, :identity)
    }.freeze

    SLEEP_TYPE = "HKCategoryTypeIdentifierSleepAnalysis".freeze

    # Apple calls light sleep "core". Exports from before iOS 16 only have
    # the plain "Asleep" value, with no stage breakdown.
    SLEEP_STAGES = {
      "HKCategoryValueSleepAnalysisAsleepDeep" => :deep,
      "HKCategoryValueSleepAnalysisAsleepREM" => :rem,
      "HKCategoryValueSleepAnalysisAsleepCore" => :core,
      "HKCategoryValueSleepAnalysisAsleepUnspecified" => :unspecified,
      "HKCategoryValueSleepAnalysisAsleep" => :unspecified,
      "HKCategoryValueSleepAnalysisAwake" => :awake,
      "HKCategoryValueSleepAnalysisInBed" => :in_bed
    }.freeze

    WORKOUT_PREFIX = "HKWorkoutActivityType".freeze

    # Names that read better than a plain snake_case of Apple's identifier.
    ACTIVITY_ALIASES = {
      "HighIntensityIntervalTraining" => "hiit",
      "TraditionalStrengthTraining" => "strength_training"
    }.freeze

    module_function

    def quantity_rule(type) = QUANTITIES[type]

    def sleep?(type) = type == SLEEP_TYPE

    def sleep_stage(value) = SLEEP_STAGES[value]

    # "HKWorkoutActivityTypeRunning" => "running"
    # "HKWorkoutActivityTypeCrossCountrySkiing" => "cross_country_skiing"
    def activity_type(identifier)
      name = identifier.to_s.delete_prefix(WORKOUT_PREFIX)
      ACTIVITY_ALIASES.fetch(name) { name.gsub(/([a-z\d])([A-Z])/, "\\1_\\2").downcase }
    end
  end
end
