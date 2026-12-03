module Comparisons
  # Nightly sleep per source: total time asleep plus minutes in each stage.
  # Only main sleep counts (naps are excluded). A night is dated by the local
  # calendar day its sleep ended, so Sunday night's sleep is "Monday". If a
  # source splits one night into several sessions, they are added together.
  #
  #   sleep = Comparisons::SleepSeries.new(dates: 7.days.ago.to_date..Date.current)
  #   sleep.series        # => [Comparisons::Series (metric "sleep", minutes asleep per night), ...]
  #   sleep.nights_by_source # => { "whoop" => { Date => Night, ... }, ... }
  class SleepSeries
    STAGES = %i[deep rem light awake].freeze

    Night = Data.define(:asleep, :deep, :rem, :light, :awake) do
      def stage(name) = public_send(name)
    end

    # Stage-based total when stages exist, otherwise the source's own
    # "asleep" figure. Mirrors SleepSession#total_asleep_minutes.
    ASLEEP_SQL = <<~SQL.squish.freeze
      SUM(COALESCE(
        NULLIF(COALESCE(deep_minutes, 0) + COALESCE(rem_minutes, 0) + COALESCE(light_minutes, 0), 0),
        asleep_minutes
      ))
    SQL

    attr_reader :dates

    def initialize(dates:, time_zone: Time.zone)
      @dates = dates
      @time_zone = time_zone
    end

    def nights_by_source
      @nights_by_source ||= rows
        .group_by(&:first)
        .sort_by { |source, _| HealthData::SOURCES.keys.index(source) || HealthData::SOURCES.size }
        .to_h do |source, source_rows|
          nights = source_rows.sort_by(&:second).to_h do |(_source, date, asleep, *stages)|
            [ date, Night.new(asleep&.to_i, *stages.map { |minutes| minutes&.to_i }) ]
          end
          [ source, nights ]
        end
    end

    # Minutes asleep per night as plain series, for charts and agreement.
    def series
      nights_by_source.filter_map do |source, nights|
        values = nights.filter_map { |date, night| [ date, night.asleep.to_f ] if night.asleep }.to_h
        Series.new(source:, metric: "sleep", values:) if values.any?
      end
    end

    # Average minutes per stage across the nights in range, per source.
    # Stages a source never reports come back nil rather than zero.
    def stage_averages
      nights_by_source.transform_values do |nights|
        (%i[asleep] + STAGES).index_with do |stage|
          minutes = nights.values.filter_map { |night| night.stage(stage) }
          minutes.sum.fdiv(minutes.size) if minutes.any?
        end
      end
    end

    alias call series

    private

    def rows
      wake_day = Window.local_day_sql("sleep_sessions.end_at", @time_zone)

      SleepSession
        .main_sleep
        .where(end_at: Window.new(dates, @time_zone).to_time_range)
        .group(:source, wake_day)
        .pluck(
          :source, wake_day, Arel.sql(ASLEEP_SQL),
          *STAGES.map { |stage| Arel.sql("SUM(#{stage}_minutes)") }
        )
    end
  end
end
