require "rails_helper"

RSpec.describe AppleHealth::SleepGrouper do
  subject(:grouper) { described_class.new }

  def at(string) = Time.new("2026-11-08 #{string}:00 -0500")

  def add(stage, from, to, device: "Watch")
    grouper.add(stage:, start_at: at(from), end_at: at(to), device:)
  end

  it "keeps segments less than two hours apart in one session" do
    add(:core, "00:00", "01:00")
    add(:rem, "02:59", "03:30")

    expect(grouper.sessions.size).to eq(1)
  end

  it "starts a new session after a gap of more than two hours" do
    add(:core, "00:00", "01:00")
    add(:rem, "03:01", "03:30")

    expect(grouper.sessions.size).to eq(2)
  end

  it "measures gaps from the latest end seen, so overlapping segments do not split a session" do
    add(:in_bed, "00:00", "07:00")
    add(:core, "00:30", "01:00")
    add(:rem, "06:00", "06:30")

    expect(grouper.sessions.sole.recorder_attributes).to include(
      start_at: at("00:00"), end_at: at("07:00"), in_bed_minutes: 420, light_minutes: 30, rem_minutes: 30
    )
  end

  it "uses the session's span as in-bed time when the source wrote no In Bed record" do
    add(:core, "00:00", "01:00")
    add(:awake, "01:00", "01:15")
    add(:deep, "01:15", "02:00")

    expect(grouper.sessions.sole.recorder_attributes).to include(in_bed_minutes: 120, asleep_minutes: 105, awake_minutes: 15)
  end

  it "only marks short sessions that start in the daytime as naps" do
    add(:unspecified, "13:00", "13:45")
    add(:unspecified, "02:00", "02:45", device: "Other")

    naps = grouper.sessions.to_h { |session| [ session.device, session.nap? ] }
    expect(naps).to eq("Watch" => true, "Other" => false)
  end

  it "gives each session a stable external id so a re-import updates it in place" do
    add(:core, "00:00", "01:00")

    expect(grouper.sessions.sole.recorder_attributes[:external_id]).to eq("apple_health|sleep|Watch|2026-11-08T05:00:00Z")
  end
end
