module GoogleHealth
  # Converts between Ruby dates and the API's civil (user-local) date shapes.
  #
  #   Date:           { "year": 2026, "month": 11, "day": 30 }
  #   CivilDateTime:  { "date": { ...Date... }, "time": { "hours": 0, ... } }
  #
  # https://developers.google.com/health/reference/rest/Shared.Types/Date
  # Civil dates are in the user's own time zone. The API doesn't tell us that
  # zone for daily records, so days are anchored to the app's time zone
  # (config.time_zone), which is the user's zone for this single-user app.
  module CivilDate
    module_function

    def parse(date_json)
      return if date_json.blank?

      Date.new(date_json.fetch("year"), date_json.fetch("month"), date_json.fetch("day"))
    end

    def to_civil_date_time(date)
      {
        date: { year: date.year, month: date.month, day: date.day },
        time: { hours: 0, minutes: 0, seconds: 0, nanos: 0 }
      }
    end

    # The [start, end) times of a civil day in the app's time zone.
    def day_bounds(date)
      start_at = date.in_time_zone
      [ start_at, (date + 1).in_time_zone ]
    end
  end
end
