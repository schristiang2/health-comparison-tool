# One measurement from one source, e.g. a resting heart rate for a day or a
# single HRV reading. Point-in-time readings have start_at == end_at.
class MetricSample < ApplicationRecord
  validates :source, inclusion: { in: HealthData::SOURCES.keys }
  validates :metric, inclusion: { in: HealthData::METRICS.keys }
  validates :value, :start_at, :end_at, :fingerprint, presence: true

  scope :for_metric, ->(metric) { where(metric: metric.to_s) }
  scope :from_source, ->(source) { where(source: source.to_s) }
  scope :between, ->(range) { where(start_at: range) }
end
