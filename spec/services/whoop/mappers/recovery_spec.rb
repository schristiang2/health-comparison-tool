require "rails_helper"

RSpec.describe Whoop::Mappers::Recovery do
  let(:records) { whoop_json("recoveries")["records"] }
  let(:scored) { records.first }
  let(:wake_time) { Time.zone.parse("2026-11-20T11:20:00Z") }

  def map(record, wake_times: {})
    written = nil
    HealthData::Recorder.open(source: "whoop") do |recorder|
      written = described_class.new(recorder, wake_times: wake_times).call(record)
    end
    written
  end

  it "records recovery score, resting heart rate, HRV and SpO2 at wake-up" do
    expect(map(scored, wake_times: { scored["sleep_id"] => wake_time })).to be(true)

    values = MetricSample.from_source("whoop").to_h { |sample| [ sample.metric, sample.value.to_f ] }
    expect(values).to eq(
      "recovery_score" => 44.0,
      "resting_heart_rate" => 64.0,
      "hrv_rmssd" => 31.8136, # hrv_rmssd_milli is already ms; column keeps 4 decimals
      "oxygen_saturation" => 95.6875
    )
    expect(MetricSample.pluck(:start_at, :end_at).uniq).to eq([ [ wake_time, wake_time ] ])
    expect(MetricSample.for_metric("hrv_rmssd").sole.unit).to eq("ms")
  end

  it "keeps the absolute skin temperature in metadata instead of faking a delta" do
    map(scored)

    expect(MetricSample.where(metric: "skin_temperature_delta")).to be_empty
    expect(MetricSample.for_metric("recovery_score").sole.metadata).to include(
      "skin_temp_celsius" => 33.7, "cycle_id" => 93845, "user_calibrating" => false
    )
  end

  it "falls back to created_at when the sleep wasn't part of this sync" do
    map(scored)

    expect(MetricSample.pluck(:start_at).uniq).to eq([ Time.zone.parse("2026-11-20T11:25:44.774Z") ])
  end

  it "skips metrics WHOOP doesn't report (SpO2 needs a WHOOP 4.0)" do
    map(scored.deep_merge("score" => { "spo2_percentage" => nil }))

    expect(MetricSample.pluck(:metric)).not_to include("oxygen_saturation")
  end

  it "skips pending and unscorable recoveries" do
    expect(records.drop(1).map { |record| map(record) }).to eq([ false, false ])
    expect(MetricSample.count).to eq(0)
  end
end
