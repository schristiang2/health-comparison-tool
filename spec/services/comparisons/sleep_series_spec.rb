require "rails_helper"

RSpec.describe Comparisons::SleepSeries do
  let(:zone) { ActiveSupport::TimeZone["America/New_York"] }
  let(:dates) { Date.new(2026, 11, 9)..Date.new(2026, 11, 12) }

  def record_sleep(source, start_at:, end_at:, **fields)
    HealthData::Recorder.open(source:) { |r| r.sleep(start_at:, end_at:, **fields) }
  end

  def sleep_series = described_class.new(dates:, time_zone: zone)

  it "dates each night by the local day of waking up and totals the stages" do
    record_sleep("whoop", start_at: zone.local(2026, 11, 9, 23), end_at: zone.local(2026, 11, 10, 7),
                 deep_minutes: 80, rem_minutes: 100, light_minutes: 240, awake_minutes: 30)

    night = sleep_series.nights_by_source.fetch("whoop").fetch(Date.new(2026, 11, 10))

    expect(night).to have_attributes(asleep: 420, deep: 80, rem: 100, light: 240, awake: 30)
    expect(sleep_series.series.sole).to have_attributes(source: "whoop", metric: "sleep",
                                                        values: { Date.new(2026, 11, 10) => 420.0 })
  end

  it "uses the wake-up time in the app time zone, not UTC" do
    # Waking at 20:30 New York time on Nov 10 is 01:30 UTC on Nov 11.
    record_sleep("google_health", start_at: zone.local(2026, 11, 10, 13), end_at: zone.local(2026, 11, 10, 20, 30),
                 asleep_minutes: 400)

    expect(sleep_series.series.sole.values.keys).to eq([ Date.new(2026, 11, 10) ])
  end

  it "falls back to the source's asleep minutes when it has no stages" do
    record_sleep("apple_health", start_at: zone.local(2026, 11, 10, 23), end_at: zone.local(2026, 11, 11, 6, 30),
                 asleep_minutes: 410)

    night = sleep_series.nights_by_source.fetch("apple_health").fetch(Date.new(2026, 11, 11))
    expect(night).to have_attributes(asleep: 410, deep: nil, rem: nil)
  end

  it "excludes naps" do
    record_sleep("whoop", start_at: zone.local(2026, 11, 10, 14), end_at: zone.local(2026, 11, 10, 14, 30),
                 asleep_minutes: 25, nap: true)

    expect(sleep_series.series).to be_empty
  end

  it "adds up a night split into several sessions" do
    record_sleep("google_health", start_at: zone.local(2026, 11, 10, 23), end_at: zone.local(2026, 11, 11, 3),
                 deep_minutes: 50, rem_minutes: 40, light_minutes: 130)
    record_sleep("google_health", start_at: zone.local(2026, 11, 11, 3, 30), end_at: zone.local(2026, 11, 11, 7),
                 deep_minutes: 20, rem_minutes: 60, light_minutes: 110)

    night = sleep_series.nights_by_source.fetch("google_health").fetch(Date.new(2026, 11, 11))
    expect(night).to have_attributes(asleep: 410, deep: 70, rem: 100, light: 240)
  end

  it "averages stages per source and leaves unreported stages nil" do
    record_sleep("whoop", start_at: zone.local(2026, 11, 9, 23), end_at: zone.local(2026, 11, 10, 7),
                 deep_minutes: 80, rem_minutes: 100, light_minutes: 240, awake_minutes: 30)
    record_sleep("whoop", start_at: zone.local(2026, 11, 10, 23), end_at: zone.local(2026, 11, 11, 7),
                 deep_minutes: 60, rem_minutes: 90, light_minutes: 250, awake_minutes: 20)
    record_sleep("apple_health", start_at: zone.local(2026, 11, 10, 23), end_at: zone.local(2026, 11, 11, 6, 30),
                 asleep_minutes: 410)

    averages = sleep_series.stage_averages

    expect(averages.keys).to eq(%w[apple_health whoop])
    expect(averages["whoop"]).to eq(asleep: 410.0, deep: 70.0, rem: 95.0, light: 245.0, awake: 25.0)
    expect(averages["apple_health"]).to eq(asleep: 410.0, deep: nil, rem: nil, light: nil, awake: nil)
  end

  it "ignores nights that end outside the range" do
    record_sleep("whoop", start_at: zone.local(2026, 11, 12, 23), end_at: zone.local(2026, 11, 13, 7),
                 asleep_minutes: 400)

    expect(sleep_series.series).to be_empty
  end
end
