# A night (or nap) of sleep from one source, with stage totals in minutes.
# Apple Health calls light sleep "core"; it is stored as light_minutes.
class SleepSession < ApplicationRecord
  validates :source, inclusion: { in: HealthData::SOURCES.keys }
  validates :start_at, :end_at, :fingerprint, presence: true

  scope :from_source, ->(source) { where(source: source.to_s) }
  scope :between, ->(range) { where(start_at: range) }
  scope :main_sleep, -> { where(nap: false) }

  def total_asleep_minutes
    [ deep_minutes, rem_minutes, light_minutes ].compact.sum.nonzero? || asleep_minutes
  end
end
