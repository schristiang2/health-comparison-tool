module Comparisons
  # Rolls metric samples up into one value per source per calendar day.
  #
  #   Comparisons::DailySeries.new(metric: "resting_heart_rate", dates: 30.days.ago.to_date..Date.current).call
  #   # => [#<data Comparisons::Series source="apple_health", metric="resting_heart_rate", values={Date => 52.0, ...}>, ...]
  #
  # Days are calendar days in the app time zone (config.time_zone), computed in
  # Postgres so a reading at 23:30 local time lands on the right day even
  # though it is stored in UTC.
  class DailySeries
    # How many samples of a metric in one day become one daily value.
    #   avg:    rates and point readings (several readings a day are averaged)
    #   sum:    counts and totals (step and energy samples cover parts of a day)
    #   latest: scores where the last value of the day is the day's value
    AGGREGATIONS = {
      "resting_heart_rate" => :avg,
      "heart_rate" => :avg,
      "hrv_sdnn" => :avg,
      "hrv_rmssd" => :avg,
      "respiratory_rate" => :avg,
      "oxygen_saturation" => :avg,
      "skin_temperature_delta" => :avg,
      "steps" => :sum,
      "active_energy" => :sum,
      "recovery_score" => :latest,
      "day_strain" => :latest,
      "vo2_max" => :latest
    }.freeze

    AGGREGATE_SQL = {
      avg: "AVG(metric_samples.value)",
      sum: "SUM(metric_samples.value)",
      latest: "(ARRAY_AGG(metric_samples.value ORDER BY metric_samples.start_at DESC))[1]"
    }.freeze

    def self.aggregation_for(metric) = AGGREGATIONS.fetch(metric.to_s)

    attr_reader :metric, :dates

    def initialize(metric:, dates:, time_zone: Time.zone)
      @metric = metric.to_s
      @dates = dates
      @time_zone = time_zone
      raise ArgumentError, "unknown metric #{metric.inspect}" unless AGGREGATIONS.key?(@metric)
    end

    def call
      rows = MetricSample
        .for_metric(metric)
        .where(start_at: Window.new(dates, @time_zone).to_time_range)
        .group(:source, local_day)
        .pluck(:source, local_day, Arel.sql(AGGREGATE_SQL.fetch(self.class.aggregation_for(metric))))

      Series.build_all(rows, metric:)
    end

    private

    def local_day = Window.local_day_sql("metric_samples.start_at", @time_zone)
  end
end
