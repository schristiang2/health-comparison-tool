require "rails_helper"

RSpec.describe Comparisons::DailySeries do
  let(:zone) { ActiveSupport::TimeZone["America/New_York"] }
  let(:dates) { Date.new(2026, 11, 9)..Date.new(2026, 11, 11) }

  def record(source, metric, value, time)
    HealthData::Recorder.open(source:) { |r| r.sample(metric:, value:, start_at: time) }
  end

  def series_for(metric, time_zone: zone, range: dates)
    described_class.new(metric:, dates: range, time_zone:).call
  end

  it "defines an aggregation for every known metric" do
    expect(described_class::AGGREGATIONS.keys).to match_array(HealthData::METRICS.keys)
  end

  it "rejects metrics it cannot aggregate" do
    expect { described_class.new(metric: "made_up", dates:) }.to raise_error(ArgumentError)
  end

  it "averages rate metrics within a day" do
    record("whoop", "resting_heart_rate", 50, zone.local(2026, 11, 10, 7))
    record("whoop", "resting_heart_rate", 54, zone.local(2026, 11, 10, 19))

    expect(series_for("resting_heart_rate").sole.values).to eq(Date.new(2026, 11, 10) => 52.0)
  end

  it "sums count metrics within a day" do
    record("google_health", "steps", 3_000, zone.local(2026, 11, 10, 9))
    record("google_health", "steps", 4_500, zone.local(2026, 11, 10, 17))

    expect(series_for("steps").sole.values).to eq(Date.new(2026, 11, 10) => 7_500.0)
  end

  it "takes the latest value of the day for scores" do
    record("whoop", "day_strain", 6.2, zone.local(2026, 11, 10, 12))
    record("whoop", "day_strain", 14.8, zone.local(2026, 11, 10, 22))
    record("whoop", "day_strain", 9.1, zone.local(2026, 11, 10, 15))

    expect(series_for("day_strain").sole.values).to eq(Date.new(2026, 11, 10) => 14.8)
  end

  it "buckets readings by calendar day in the app time zone, not UTC" do
    # 22:30 in New York on Nov 10 is 03:30 UTC on Nov 11.
    record("apple_health", "steps", 1_000, zone.local(2026, 11, 10, 22, 30))

    expect(series_for("steps").sole.values.keys).to eq([ Date.new(2026, 11, 10) ])
    expect(series_for("steps", time_zone: ActiveSupport::TimeZone["Asia/Tokyo"]).sole.values.keys)
      .to eq([ Date.new(2026, 11, 11) ])
  end

  it "uses the configured time zone by default" do
    record("apple_health", "steps", 1_000, Time.zone.local(2026, 11, 10, 23, 45))

    series = described_class.new(metric: "steps", dates:).call
    expect(series.sole.values.keys).to eq([ Date.new(2026, 11, 10) ])
  end

  it "only includes readings inside the local date range" do
    record("whoop", "resting_heart_rate", 60, zone.local(2026, 11, 8, 23, 59))
    record("whoop", "resting_heart_rate", 51, zone.local(2026, 11, 9, 0, 1))
    record("whoop", "resting_heart_rate", 53, zone.local(2026, 11, 11, 23, 59))
    record("whoop", "resting_heart_rate", 70, zone.local(2026, 11, 12, 0, 1))

    expect(series_for("resting_heart_rate").sole.values)
      .to eq(Date.new(2026, 11, 9) => 51.0, Date.new(2026, 11, 11) => 53.0)
  end

  it "returns one series per source, in a stable order, without mixing sources" do
    time = zone.local(2026, 11, 10, 7)
    record("google_health", "resting_heart_rate", 56, time)
    record("apple_health", "resting_heart_rate", 52, time)
    record("whoop", "resting_heart_rate", 54, time)
    record("whoop", "hrv_rmssd", 70, time)

    series = series_for("resting_heart_rate")

    expect(series.map(&:source)).to eq(%w[apple_health whoop google_health])
    expect(series.map { |s| s[Date.new(2026, 11, 10)] }).to eq([ 52.0, 54.0, 56.0 ])
    expect(series.map(&:metric).uniq).to eq([ "resting_heart_rate" ])
  end

  it "returns nothing when there is no data" do
    expect(series_for("steps")).to eq([])
  end
end
