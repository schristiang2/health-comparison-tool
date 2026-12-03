module Comparisons
  # Every page that can be opened at /compare/:key, and how to present it.
  #
  # Most entries map one-to-one onto a HealthData metric. Two are special:
  #
  # * "hrv" shows SDNN (Apple Health) and RMSSD (WHOOP, Fitbit) side by side.
  #   They are different statistics, so only series that share a metric are
  #   ever compared numerically (see Comparisons::Agreement).
  # * "sleep" reads from sleep_sessions rather than metric_samples.
  module Catalog
    Entry = Data.define(:key, :label, :metrics, :unit, :precision, :note, :measure_labels, :chart_unit, :chart_divisor) do
      def sleep? = key == "sleep"

      def multi_measure? = metrics.size > 1

      # "WHOOP" on most pages, "WHOOP (RMSSD)" where measures are mixed.
      def series_label(series)
        return series.source_label unless multi_measure?

        "#{series.source_label} (#{measure_labels.fetch(series.metric)})"
      end
    end

    # Listed first wherever pages are listed; the rest follow in METRICS order.
    FEATURED = %w[resting_heart_rate hrv sleep steps].freeze

    DEFAULTS = { precision: 1, note: nil, measure_labels: {}, chart_unit: nil, chart_divisor: 1 }.freeze

    NOTES = {
      "resting_heart_rate" => "Each device estimates resting heart rate its own way: WHOOP and Fitbit lean on " \
        "readings taken while you sleep, while Apple Watch uses readings taken while you are still during the day. " \
        "A steady offset between sources is normal; what matters is whether they move together.",
      "hrv" => "Apple Health records SDNN (the standard deviation of beat-to-beat intervals, usually from short " \
        "spot readings during the day). WHOOP and Fitbit record RMSSD (the root mean square of successive " \
        "differences, measured overnight). They are related but not interchangeable, so they are shown side by " \
        "side for context and only RMSSD sources are compared with each other.",
      "hrv_sdnn" => "SDNN: the standard deviation of beat-to-beat intervals. Apple Health records it from short " \
        "spot readings. It is not directly comparable with RMSSD.",
      "hrv_rmssd" => "RMSSD: the root mean square of successive beat-to-beat differences, which WHOOP and Fitbit " \
        "measure overnight. It is not directly comparable with Apple's SDNN.",
      "sleep" => "Total sleep is deep + REM + light (Apple calls light sleep \"core\"), not counting time awake " \
        "in bed. Only main sleep is included, not naps, and each night is dated by the morning you woke up.",
      "steps" => "Summed per calendar day. An iPhone and an Apple Watch can both count the same steps, so Apple " \
        "Health totals can run high if an export contains both devices.",
      "active_energy" => "Calories burned through activity, summed per day. Resting (basal) energy is not included.",
      "recovery_score" => "WHOOP's 0–100% readiness score, built from HRV, resting heart rate, respiratory rate " \
        "and sleep. Other sources have no direct equivalent.",
      "day_strain" => "WHOOP's 0–21 cardiovascular load score. It accumulates through the day, so the last " \
        "value recorded each day is shown.",
      "vo2_max" => "An estimate of aerobic fitness. Each device uses its own model, so offsets are expected; " \
        "the latest estimate each day is shown."
    }.freeze

    OVERRIDES = {
      "steps" => { precision: 0 },
      "active_energy" => { precision: 0 },
      "recovery_score" => { precision: 0 },
      "oxygen_saturation" => { precision: 1 },
      "skin_temperature_delta" => { precision: 2 }
    }.freeze

    def self.build_entries
      single = HealthData::METRICS.to_h do |metric, definition|
        attrs = DEFAULTS.merge(
          key: metric, label: definition[:label], metrics: [ metric ], unit: definition[:unit], note: NOTES[metric]
        ).merge(OVERRIDES.fetch(metric, {}))
        [ metric, Entry.new(**attrs) ]
      end

      hrv = Entry.new(**DEFAULTS.merge(
        key: "hrv", label: "Heart rate variability", metrics: %w[hrv_rmssd hrv_sdnn], unit: "ms",
        note: NOTES["hrv"], measure_labels: { "hrv_rmssd" => "RMSSD", "hrv_sdnn" => "SDNN" }
      ))
      sleep = Entry.new(**DEFAULTS.merge(
        key: "sleep", label: "Sleep", metrics: [ "sleep" ], unit: "min", precision: 0,
        note: NOTES["sleep"], chart_unit: "hours", chart_divisor: 60
      ))

      all = single.merge("hrv" => hrv, "sleep" => sleep)
      FEATURED.to_h { |key| [ key, all.fetch(key) ] }.merge(all.except(*FEATURED)).freeze
    end
    private_class_method :build_entries

    ENTRIES = build_entries

    def self.keys = ENTRIES.keys

    def self.find(key) = ENTRIES[key.to_s]

    def self.fetch(key) = ENTRIES.fetch(key.to_s)
  end
end
