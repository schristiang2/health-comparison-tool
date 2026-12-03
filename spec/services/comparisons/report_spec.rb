require "rails_helper"

RSpec.describe Comparisons::Report do
  let(:today) { Time.zone.today }
  let(:period) { Comparisons::Period.new(7) }

  def report(key) = described_class.new(Comparisons::Catalog.fetch(key), period, today:)

  def record(source, metric, value, date)
    HealthData::Recorder.open(source:) { |r| r.sample(metric:, value:, start_at: date.in_time_zone.change(hour: 8)) }
  end

  it "covers the last N days ending today" do
    expect(report("steps").dates).to eq((today - 6)..today)
  end

  it "shows SDNN and RMSSD on the HRV page but only compares RMSSD with RMSSD" do
    [ 1, 2, 3 ].each do |ago|
      record("apple_health", "hrv_sdnn", 40 + ago, today - ago)
      record("whoop", "hrv_rmssd", 60 + ago, today - ago)
      record("google_health", "hrv_rmssd", 55 + ago, today - ago)
    end

    hrv = report("hrv")

    expect(hrv.series.map { |s| [ s.source, s.metric ] })
      .to contain_exactly(%w[apple_health hrv_sdnn], %w[whoop hrv_rmssd], %w[google_health hrv_rmssd])
    expect(hrv.agreement.pairs.map { |p| [ p.a.source, p.b.source ] }).to eq([ %w[whoop google_health] ])
    expect(hrv.agreement.pairs.sole.mean_difference).to eq(5.0)
  end

  it "reads sleep from sleep sessions" do
    HealthData::Recorder.open(source: "whoop") do |r|
      r.sleep(start_at: (today - 1).in_time_zone.change(hour: 23), end_at: today.in_time_zone.change(hour: 7),
              deep_minutes: 90, rem_minutes: 90, light_minutes: 240)
    end

    sleep_report = report("sleep")

    expect(sleep_report.series.sole.values).to eq(today => 420.0)
    expect(sleep_report.sleep_stage_averages.fetch("whoop")).to include(deep: 90.0)
  end

  it "lists days with data newest first" do
    record("whoop", "steps", 1, today - 3)
    record("google_health", "steps", 1, today - 1)

    expect(report("steps").dates_with_data).to eq([ today - 1, today - 3 ])
  end
end
