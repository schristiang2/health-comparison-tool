# A record of one import or sync: an Apple Health file (uploaded, dropped in
# the folder, or passed on the command line) or one API sync run.
class ImportRun < ApplicationRecord
  ORIGINS = %w[upload drop_folder cli api_sync].freeze

  has_one_attached :file

  enum :status, { pending: "pending", running: "running", succeeded: "succeeded", failed: "failed" },
       default: :pending, validate: true

  validates :source, inclusion: { in: HealthData::SOURCES.keys }
  validates :origin, inclusion: { in: ORIGINS }

  scope :recent, -> { order(created_at: :desc) }

  def start!
    update!(status: :running, started_at: Time.current, error_message: nil)
  end

  def succeed!(counts = {})
    update!(status: :succeeded, finished_at: Time.current, **counts.slice(:records_seen, :records_imported, :records_skipped))
  end

  def fail!(error)
    update!(status: :failed, finished_at: Time.current, error_message: error.respond_to?(:message) ? error.message : error.to_s)
  end

  def duration
    return unless started_at && finished_at
    finished_at - started_at
  end
end
