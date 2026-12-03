# An OAuth connection to an API-based source (WHOOP, Google Health).
# Apple Health has no API, so it never has a Connection; it arrives as files.
class Connection < ApplicationRecord
  PROVIDERS = %w[whoop google_health].freeze

  encrypts :access_token
  encrypts :refresh_token

  validates :provider, presence: true, inclusion: { in: PROVIDERS }, uniqueness: true

  enum :status, { connected: "connected", needs_reauth: "needs_reauth", error: "error" },
       default: :connected, validate: true

  has_many :import_runs, foreign_key: :source, primary_key: :provider, inverse_of: false

  def self.for(provider) = find_by(provider: provider.to_s)

  def token_expired?(skew: 60.seconds)
    expires_at.present? && expires_at <= skew.from_now
  end

  def label = HealthData.source_label(provider)
end
