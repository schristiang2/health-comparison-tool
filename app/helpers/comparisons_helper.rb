module ComparisonsHelper
  # How units read next to a number. Units not listed are shown as stored.
  UNIT_DISPLAY = { "count" => "steps", "strain" => "", "%" => "%" }.freeze

  def metric_unit_label(entry)
    UNIT_DISPLAY.fetch(entry.unit, entry.unit).to_s
  end

  # 52.3 bpm, 8,412 steps, 7h 32m, 64%.
  def format_metric_value(value, entry)
    return "—" if value.nil?
    return format_minutes(value) if entry.sleep?

    number = number_with_precision(value, precision: entry.precision, delimiter: ",")
    join_unit(number, metric_unit_label(entry))
  end

  # The same, with an explicit sign, for differences between sources.
  def format_metric_difference(value, entry)
    return "—" if value.nil?

    sign = value.negative? ? "−" : "+"
    "#{sign}#{format_metric_value(value.abs, entry)}"
  end

  def format_minutes(minutes)
    return "—" if minutes.nil?

    hours, mins = minutes.round.divmod(60)
    hours.zero? ? "#{mins}m" : "#{hours}h #{mins.to_s.rjust(2, "0")}m"
  end

  def format_correlation(value)
    value.nil? ? "—" : number_with_precision(value, precision: 2)
  end

  # Plain-language reading of Pearson's r.
  def correlation_strength(value)
    return "not enough overlapping days" if value.nil?

    case value.abs
    when 0.7.. then "strong"
    when 0.4...0.7 then "moderate"
    when 0.2...0.4 then "weak"
    else "little or none"
    end
  end

  # "WHOOP reads 1.8 bpm higher than Apple Health on average."
  def bias_sentence(pair, entry)
    return "No days where both have a value." unless pair.overlapping?

    difference = pair.mean_difference
    rounded = difference.round(entry.precision)
    return "#{pair.a.source_label} and #{pair.b.source_label} match on average." if rounded.zero?

    higher, lower = difference.positive? ? [ pair.a, pair.b ] : [ pair.b, pair.a ]
    amount = format_metric_value(difference.abs, entry)
    "#{entry.series_label(higher)} reads #{amount} higher than #{entry.series_label(lower)} on average."
  end

  # JSON for the Stimulus chart controller: one label per day in the period and
  # one dataset per series, with nil on days a source has no value.
  def chart_data(report, compact: false)
    entry = report.entry
    dates = report.dates.to_a
    primary_metric = entry.metrics.first

    {
      compact:,
      unit: entry.chart_unit || metric_unit_label(entry),
      labels: dates.map { |date| date.strftime("%b %-d") },
      datasets: report.series.map do |series|
        {
          label: entry.series_label(series),
          source: series.source,
          dashed: series.metric != primary_metric,
          values: dates.map { |date| chart_value(series[date], entry) }
        }
      end
    }
  end

  private

  def chart_value(value, entry)
    return if value.nil?

    (value / entry.chart_divisor).round(entry.sleep? ? 2 : [ entry.precision, 1 ].max)
  end

  def join_unit(number, unit)
    return number if unit.blank?
    return "#{number}#{unit}" if unit == "%"

    "#{number} #{unit}"
  end
end
