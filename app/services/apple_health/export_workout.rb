module AppleHealth
  # One <Workout> element from export.xml.
  #
  # Older exports put totals on the element itself (totalEnergyBurned,
  # totalDistance). Exports from iOS 16 on leave those out and add
  # <WorkoutStatistics> children instead. #energy, #distance and #heart_rate
  # read whichever is present.
  class ExportWorkout < Data.define(:activity_type, :source_name, :start_at, :end_at,
                                    :duration, :total_energy, :total_distance, :statistics)
    Quantity = Data.define(:value, :unit)

    Statistic = Data.define(:type, :unit, :sum, :average, :minimum, :maximum)

    ENERGY_TYPE = "HKQuantityTypeIdentifierActiveEnergyBurned".freeze
    HEART_RATE_TYPE = "HKQuantityTypeIdentifierHeartRate".freeze
    DISTANCE_TYPES = %w[
      HKQuantityTypeIdentifierDistanceWalkingRunning
      HKQuantityTypeIdentifierDistanceCycling
      HKQuantityTypeIdentifierDistanceSwimming
      HKQuantityTypeIdentifierDistanceWheelchair
      HKQuantityTypeIdentifierDistanceDownhillSnowSports
      HKQuantityTypeIdentifierDistanceRowing
      HKQuantityTypeIdentifierDistancePaddleSports
      HKQuantityTypeIdentifierDistanceCrossCountrySkiing
      HKQuantityTypeIdentifierDistanceSkatingSports
    ].freeze

    def energy = total_energy || statistic_sum([ ENERGY_TYPE ])

    def distance = total_distance || statistic_sum(DISTANCE_TYPES)

    def heart_rate = statistics.find { |statistic| statistic.type == HEART_RATE_TYPE }

    private

    def statistic_sum(types)
      statistic = statistics.find { |s| types.include?(s.type) && s.sum }
      Quantity.new(statistic.sum, statistic.unit) if statistic
    end
  end
end
