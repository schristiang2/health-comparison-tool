require "rails_helper"

RSpec.describe HealthData::Recorder do
  let(:start_at) { Time.zone.parse("2026-11-01 07:00") }

  it "writes samples, sleep sessions and workouts" do
    result = described_class.open(source: "whoop") do |r|
      r.sample(metric: "resting_heart_rate", value: 52, start_at:)
      r.sleep(start_at: start_at - 8.hours, end_at: start_at, deep_minutes: 80, rem_minutes: 95, light_minutes: 230)
      r.workout(activity_type: "running", start_at:, end_at: start_at + 45.minutes, energy_kcal: 480)
    end

    expect(result.seen).to eq(3)
    expect(MetricSample.sole).to have_attributes(source: "whoop", metric: "resting_heart_rate", value: 52, unit: "bpm")
    expect(SleepSession.sole.total_asleep_minutes).to eq(405)
    expect(Workout.sole.duration_minutes).to eq(45.0)
  end

  it "does not duplicate rows when the same data is recorded twice" do
    2.times do
      described_class.open(source: "apple_health") do |r|
        r.sample(metric: "hrv_sdnn", value: 41.2, start_at:, device: "Apple Watch")
      end
    end

    expect(MetricSample.count).to eq(1)
  end

  it "updates in place when a source re-sends a record with the same external id" do
    described_class.open(source: "whoop") { |r| r.sample(metric: "recovery_score", value: 60, start_at:, external_id: "cycle-1") }
    described_class.open(source: "whoop") { |r| r.sample(metric: "recovery_score", value: 64, start_at:, external_id: "cycle-1") }

    expect(MetricSample.sole.value).to eq(64)
  end

  it "flushes in batches" do
    described_class.open(source: "google_health", batch_size: 2) do |r|
      5.times { |i| r.sample(metric: "steps", value: 1000 + i, start_at: start_at + i.days) }
    end

    expect(MetricSample.count).to eq(5)
  end

  it "rejects unknown sources and metrics" do
    expect { described_class.new(source: "garmin") }.to raise_error(ArgumentError)
    expect {
      described_class.open(source: "whoop") { |r| r.sample(metric: "made_up", value: 1, start_at:) }
    }.to raise_error(ArgumentError)
  end
end
