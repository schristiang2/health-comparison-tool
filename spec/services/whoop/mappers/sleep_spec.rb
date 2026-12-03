require "rails_helper"

RSpec.describe Whoop::Mappers::Sleep do
  let(:records) { whoop_json("sleeps")["records"] }

  def map(*records)
    mapper = nil
    HealthData::Recorder.open(source: "whoop") do |recorder|
      mapper = described_class.new(recorder)
      records.each { |record| mapper.call(record) }
    end
    mapper
  end

  it "converts stage milliseconds to minutes (slow wave sleep is deep sleep)" do
    map(records.first)

    expect(SleepSession.sole).to have_attributes(
      source: "whoop",
      start_at: Time.zone.parse("2026-11-20T03:10:00Z"),
      end_at: Time.zone.parse("2026-11-20T11:20:00Z"),
      light_minutes: 240,   # 14,400,000 ms
      deep_minutes: 90,     #  5,400,000 ms
      rem_minutes: 121,     #  7,230,000 ms = 120.5 min
      awake_minutes: 40,
      in_bed_minutes: 491,  # 29,430,000 ms = 490.5 min
      asleep_minutes: 451,  # summed in ms before rounding
      score: 98,            # sleep_performance_percentage
      efficiency: 91.70,    # sleep_efficiency_percentage
      nap: false
    )
    expect(SleepSession.sole.metadata).to include("cycle_id" => 93845, "disturbance_count" => 12, "sleep_cycle_count" => 4)
  end

  it "records the night's respiratory rate as a sample spanning the sleep" do
    map(records.first)

    expect(MetricSample.for_metric("respiratory_rate").sole).to have_attributes(
      value: 16.1133, unit: "breaths/min",
      start_at: Time.zone.parse("2026-11-20T03:10:00Z"),
      end_at: Time.zone.parse("2026-11-20T11:20:00Z")
    )
  end

  it "flags naps" do
    map(records.second)

    expect(SleepSession.sole).to have_attributes(nap: true, light_minutes: 20, deep_minutes: 5, rem_minutes: 0)
  end

  it "skips sleeps that aren't scored but still remembers when they ended" do
    mapper = map(records.third)

    expect(SleepSession.count).to eq(0)
    expect(mapper.wake_times).to eq(records.third["id"] => Time.zone.parse("2026-11-21T10:55:00Z"))
  end
end
