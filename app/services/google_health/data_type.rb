module GoogleHealth
  # Naming for one Google Health data type. The API spells the same type
  # three ways: kebab-case in URLs ("daily-resting-heart-rate"), snake_case in
  # filters ("daily_resting_heart_rate.date") and camelCase as the JSON key
  # holding the value ("dailyRestingHeartRate").
  # https://developers.google.com/health/data-types
  DataType = Data.define(:id) do
    def filter_field = id.underscore

    def json_key = id.underscore.camelize(:lower)

    def to_s = id
  end
end
