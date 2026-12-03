# Shared vocabulary for every data source. Importers and API syncs map their
# raw data onto these sources and metric keys so the comparison views never
# need to know where a number came from.
module HealthData
  SOURCES = {
    "apple_health" => "Apple Health",
    "whoop" => "WHOOP",
    "google_health" => "Fitbit (Google Health)"
  }.freeze

  # metric key => { label:, unit: }
  # Units are normalized on the way in (e.g. WHOOP's HRV in milliseconds,
  # energy in kilocalories, distance in meters).
  METRICS = {
    "resting_heart_rate" => { label: "Resting heart rate", unit: "bpm" },
    "heart_rate" => { label: "Heart rate", unit: "bpm" },
    # Apple Health reports SDNN; WHOOP and Fitbit report RMSSD. They are related
    # but not interchangeable, so they stay separate metrics.
    "hrv_sdnn" => { label: "HRV (SDNN)", unit: "ms" },
    "hrv_rmssd" => { label: "HRV (RMSSD)", unit: "ms" },
    "respiratory_rate" => { label: "Respiratory rate", unit: "breaths/min" },
    "oxygen_saturation" => { label: "Blood oxygen", unit: "%" },
    "skin_temperature_delta" => { label: "Skin temperature change", unit: "°C" },
    "steps" => { label: "Steps", unit: "count" },
    "active_energy" => { label: "Active energy", unit: "kcal" },
    "recovery_score" => { label: "Recovery score", unit: "%" },
    "day_strain" => { label: "Day strain", unit: "strain" },
    "vo2_max" => { label: "VO2 max", unit: "mL/kg/min" }
  }.freeze

  def self.source_label(source) = SOURCES.fetch(source.to_s, source.to_s.humanize)
  def self.metric_label(metric) = METRICS.dig(metric.to_s, :label) || metric.to_s.humanize
  def self.metric_unit(metric) = METRICS.dig(metric.to_s, :unit)
end
