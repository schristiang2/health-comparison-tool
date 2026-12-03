module Comparisons
  # Turns a range of calendar dates in the app time zone into the timestamps
  # that bound them, and provides the SQL that maps a stored (UTC) timestamp
  # back onto a local calendar date.
  class Window
    # Rails stores datetimes as UTC in `timestamp without time zone` columns,
    # so the value is first marked as UTC, then converted to local time.
    def self.local_day_sql(column, time_zone = Time.zone)
      Arel.sql(ActiveRecord::Base.sanitize_sql_array(
        [ "(date_trunc('day', (#{column} AT TIME ZONE 'UTC') AT TIME ZONE ?))::date", time_zone.tzinfo.name ]
      ))
    end

    def initialize(dates, time_zone = Time.zone)
      @dates = dates
      @time_zone = time_zone
    end

    # Local midnight at the start of the first day up to (not including) local
    # midnight after the last day.
    def to_time_range
      @dates.first.in_time_zone(@time_zone)...(@dates.last + 1).in_time_zone(@time_zone)
    end
  end
end
