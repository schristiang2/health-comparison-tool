class Workout < ApplicationRecord
  validates :source, inclusion: { in: HealthData::SOURCES.keys }
  validates :activity_type, :start_at, :end_at, :fingerprint, presence: true

  scope :from_source, ->(source) { where(source: source.to_s) }
  scope :between, ->(range) { where(start_at: range) }

  def duration_minutes = ((end_at - start_at) / 60.0).round(1)
end
