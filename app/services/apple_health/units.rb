module AppleHealth
  # Converts Apple Health values into the units HealthData stores. Every
  # converter takes (value, unit) and returns nil for a unit it does not
  # know, so the caller can skip the record instead of storing a wrong number.
  module Units
    KILOCALORIES_PER = {
      "kcal" => 1.0,
      "Cal" => 1.0, # a food Calorie is a kilocalorie
      "kJ" => 1 / 4.184,
      "cal" => 0.001,
      "J" => 1 / 4184.0
    }.freeze

    METERS_PER = {
      "m" => 1.0,
      "km" => 1000.0,
      "cm" => 0.01,
      "mi" => 1609.344,
      "yd" => 0.9144,
      "ft" => 0.3048
    }.freeze

    MINUTES_PER = {
      "min" => 1.0,
      "s" => 1 / 60.0,
      "hr" => 60.0,
      "ms" => 1 / 60_000.0
    }.freeze

    PRECISION = 4

    module_function

    def identity(value, _unit = nil) = value

    def kilocalories(value, unit) = scale(value, KILOCALORIES_PER[unit])

    def meters(value, unit) = scale(value, METERS_PER[unit])

    def minutes(value, unit) = scale(value, MINUTES_PER[unit])

    # Apple stores blood oxygen as a 0-1 fraction with the unit "%".
    def percent(value, _unit)
      return if value.nil?

      (value <= 1.0 ? value * 100 : value).round(PRECISION)
    end

    def scale(value, factor)
      return if value.nil? || factor.nil?

      (value * factor).round(PRECISION)
    end
  end
end
