module Comparisons
  # One line on a chart: the daily values of one metric from one source.
  #
  #   values: { Date => Float }, only for days that have a value.
  Series = Data.define(:source, :metric, :values) do
    # rows: [[source, date, value], ...] as plucked from a grouped query.
    # Returns one series per source that has data, in HealthData::SOURCES order.
    def self.build_all(rows, metric:)
      by_source = rows.group_by(&:first)
      HealthData::SOURCES.keys.filter_map do |source|
        next unless by_source.key?(source)

        values = by_source[source].to_h { |(_source, date, value)| [ date, value.to_f ] }
        new(source:, metric:, values: values.sort.to_h)
      end
    end

    def key = "#{source}:#{metric}"

    def source_label = HealthData.source_label(source)

    def [](date) = values[date]

    def empty? = values.empty?

    def dates = values.keys.sort

    def latest_date = values.keys.max

    def latest_value = values[latest_date]

    def mean
      return if values.empty?

      values.values.sum / values.size
    end
  end
end
