module Comparisons
  # Everything one comparison page (or dashboard card) needs for one catalog
  # entry over one period: the series per source, how they agree, and for
  # sleep the stage breakdown. Queries run lazily and once.
  #
  #   report = Comparisons::Report.new(Comparisons::Catalog.fetch("hrv"), Comparisons::Period.new(30))
  #   report.series     # one Comparisons::Series per source (and measure) with data
  #   report.agreement  # Comparisons::Agreement (only like-for-like pairs)
  class Report
    attr_reader :entry, :period

    delegate :key, :label, :unit, :note, to: :entry

    def initialize(entry, period, today: Time.zone.today)
      @entry = entry
      @period = period
      @today = today
    end

    def dates = period.dates(today: @today)

    def series
      @series ||= if entry.sleep?
        sleep_series.series
      else
        entry.metrics.flat_map { |metric| DailySeries.new(metric:, dates:).call }
      end
    end

    def agreement = @agreement ||= Agreement.new(series)

    def empty? = series.empty?

    # Only meaningful for the sleep entry.
    def sleep_stage_averages = entry.sleep? ? sleep_series.stage_averages : {}

    # Days that have any value from any series, newest first.
    def dates_with_data = series.flat_map(&:dates).uniq.sort.reverse

    private

    def sleep_series = @sleep_series ||= SleepSeries.new(dates:)
  end
end
