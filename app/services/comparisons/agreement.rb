module Comparisons
  # How closely sources agree, pair by pair, on the days both have a value.
  #
  #   Comparisons::Agreement.new(series).pairs
  #   # => [#<data Pair a=<apple_health>, b=<whoop>, days=28, mean_difference=-1.9, ...>, ...]
  #
  # Only series that measure the same metric are paired. In particular Apple's
  # SDNN is never compared with WHOOP's or Fitbit's RMSSD.
  class Agreement
    # Correlation over one or two points is meaningless (two points are always
    # perfectly correlated), so it needs at least this many shared days.
    MIN_DAYS_FOR_CORRELATION = 3

    Pair = Data.define(:a, :b, :days, :mean_difference, :mean_absolute_difference, :correlation) do
      # Average of (a - b): positive means `a` tends to read higher than `b`.
      def bias = mean_difference

      def overlapping? = days.positive?

      def label = "#{a.source_label} vs #{b.source_label}"
    end

    def initialize(series)
      @series = series
    end

    def pairs
      @pairs ||= @series.combination(2).filter_map { |a, b| compare(a, b) if a.metric == b.metric }
    end

    # Days on which at least two comparable sources have a value.
    def overlapping_dates
      @series.group_by(&:metric).values.flat_map do |same_metric|
        same_metric.flat_map(&:dates).tally.select { |_date, count| count >= 2 }.keys
      end.uniq.sort
    end

    private

    def compare(a, b)
      shared = a.values.keys & b.values.keys
      return Pair.new(a:, b:, days: 0, mean_difference: nil, mean_absolute_difference: nil, correlation: nil) if shared.empty?

      xs = shared.map { |date| a[date] }
      ys = shared.map { |date| b[date] }
      differences = xs.zip(ys).map { |x, y| x - y }

      Pair.new(
        a:, b:, days: shared.size,
        mean_difference: mean(differences),
        mean_absolute_difference: mean(differences.map(&:abs)),
        correlation: pearson(xs, ys)
      )
    end

    def mean(values) = values.sum.fdiv(values.size)

    # Pearson's r, or nil when there are too few days or one side never
    # varies (the coefficient is undefined when a standard deviation is 0).
    def pearson(xs, ys)
      return if xs.size < MIN_DAYS_FOR_CORRELATION

      mean_x = mean(xs)
      mean_y = mean(ys)
      dx = xs.map { |x| x - mean_x }
      dy = ys.map { |y| y - mean_y }

      covariance = dx.zip(dy).sum { |x, y| x * y }
      spread = Math.sqrt(dx.sum { |x| x**2 } * dy.sum { |y| y**2 })
      return if spread.zero?

      (covariance / spread).clamp(-1.0, 1.0)
    end
  end
end
