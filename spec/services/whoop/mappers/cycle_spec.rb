require "rails_helper"

RSpec.describe Whoop::Mappers::Cycle do
  let(:records) { whoop_json("cycles")["records"] }
  let(:now) { Time.zone.parse("2026-11-20T20:00:00Z") }

  def map(record)
    written = nil
    HealthData::Recorder.open(source: "whoop") do |recorder|
      written = described_class.new(recorder, now: now).call(record)
    end
    written
  end

  it "records day strain and steps over the cycle" do
    expect(map(records.first)).to be(true)

    strain = MetricSample.for_metric("day_strain").sole
    expect(strain).to have_attributes(
      value: 12.5,
      start_at: Time.zone.parse("2026-11-19T11:25:44.774Z"),
      end_at: Time.zone.parse("2026-11-20T11:25:00Z")
    )
    expect(MetricSample.for_metric("steps").sole.value).to eq(9412)
  end

  it "keeps cycle energy (total, not active) in metadata as kJ and kcal" do
    map(records.first)

    expect(MetricSample.where(metric: "active_energy")).to be_empty
    expect(MetricSample.for_metric("day_strain").sole.metadata).to include(
      "kilojoule" => 8288.297, "total_energy_kcal" => 1980.95,
      "average_heart_rate" => 68, "max_heart_rate" => 141, "in_progress" => false
    )
  end

  it "records the current cycle up to now and flags it in progress" do
    map(records.second)

    strain = MetricSample.for_metric("day_strain").sole
    expect(strain).to have_attributes(value: 5.2961, end_at: now)
    expect(strain.metadata["in_progress"]).to be(true)
    expect(MetricSample.for_metric("steps")).to be_empty
  end

  it "skips cycles that aren't scored yet" do
    expect(map(records.third)).to be(false)
    expect(MetricSample.count).to eq(0)
  end
end
