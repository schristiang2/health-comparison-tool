require "rails_helper"

RSpec.describe Whoop::Mappers::Workout do
  let(:records) { whoop_json("workouts")["records"] }

  def map(record)
    written = nil
    HealthData::Recorder.open(source: "whoop") do |recorder|
      written = described_class.new(recorder).call(record)
    end
    written
  end

  it "maps a scored workout, converting kilojoules to kilocalories" do
    expect(map(records.first)).to be(true)

    expect(Workout.sole).to have_attributes(
      source: "whoop",
      activity_type: "running",
      start_at: Time.zone.parse("2026-11-20T14:00:00Z"),
      end_at: Time.zone.parse("2026-11-20T14:45:00Z"),
      energy_kcal: 375.08, # 1569.34 kJ / 4.184
      distance_meters: 7200.5,
      average_heart_rate: 123,
      max_heart_rate: 146,
      strain: 8.246
    )
    expect(Workout.sole.metadata).to include(
      "sport_name" => "running", "sport_id" => 0, "kilojoule" => 1569.34,
      "zone_minutes" => { "zero" => 0, "one" => 5, "two" => 10, "three" => 20, "four" => 10, "five" => 0 }
    )
  end

  it "turns multi-word sport names into snake_case activity types and allows missing distance" do
    map(records.second)

    expect(Workout.sole).to have_attributes(activity_type: "functional_fitness", distance_meters: nil, energy_kcal: 600.0)
  end

  it "skips unscorable workouts" do
    expect(map(records.third)).to be(false)
    expect(Workout.count).to eq(0)
  end
end
