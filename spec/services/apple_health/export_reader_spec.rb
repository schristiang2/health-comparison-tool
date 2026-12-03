require "rails_helper"

RSpec.describe AppleHealth::ExportReader do
  let(:tmp) { Pathname.new(Dir.mktmpdir) }

  after { FileUtils.rm_rf(tmp) }

  let(:entries) { described_class.new(apple_health_fixture_path).to_a }
  let(:records) { entries.grep(AppleHealth::ExportRecord) }
  let(:workouts) { entries.grep(AppleHealth::ExportWorkout) }

  it "yields every Record and Workout element and nothing else" do
    expect(records.size).to eq(30)
    expect(workouts.size).to eq(3)
  end

  it "parses records, keeping the UTC offset Apple wrote" do
    resting = records.find { |r| r.type == "HKQuantityTypeIdentifierRestingHeartRate" }

    expect(resting).to have_attributes(value: "52", numeric_value: 52.0, unit: "count/min", source_name: "Test Watch")
    expect(resting.start_at).to eq(Time.new(2026, 11, 8, 0, 5, 0, "-05:00"))
    expect(resting.start_at.utc_offset).to eq(-5 * 3600)
    expect(resting.local_date).to eq(Date.new(2026, 11, 8))
  end

  it "reads totals from workout attributes (older exports)" do
    running = workouts.find { |w| w.activity_type == "HKWorkoutActivityTypeRunning" }

    expect(running.energy).to have_attributes(value: 300.0, unit: "kcal")
    expect(running.distance).to have_attributes(value: 5.0, unit: "km")
    expect(running.duration).to have_attributes(value: 30.0, unit: "min")
  end

  it "reads totals from WorkoutStatistics children (iOS 16+ exports)" do
    cycling = workouts.find { |w| w.activity_type == "HKWorkoutActivityTypeCycling" }

    expect(cycling.total_energy).to be_nil
    expect(cycling.energy).to have_attributes(value: 2092.0, unit: "kJ")
    expect(cycling.distance).to have_attributes(value: 12.5, unit: "mi")
    expect(cycling.heart_rate).to have_attributes(average: 141.5, maximum: 168.0)
  end

  it "handles self-closing workouts without totals" do
    hiit = workouts.find { |w| w.activity_type == "HKWorkoutActivityTypeHighIntensityIntervalTraining" }

    expect(hiit).to have_attributes(energy: nil, distance: nil, heart_rate: nil, statistics: [])
  end

  it "streams export.xml out of the Health app's export.zip" do
    zip = build_apple_health_zip(tmp.join("export.zip"))

    expect(described_class.new(zip).to_a).to eq(entries)
  end

  it "rejects a zip without an export.xml" do
    zip = build_apple_health_zip(tmp.join("export.zip"), entry: "apple_health_export/notes.xml")

    expect { described_class.new(zip).to_a }.to raise_error(described_class::UnsupportedFile, /does not contain an export.xml/)
  end

  it "rejects files that are neither XML nor zip" do
    path = tmp.join("export.xml").tap { |p| p.write("just some text") }

    expect { described_class.new(path).to_a }.to raise_error(described_class::UnsupportedFile)
  end

  describe ".format_of" do
    it "sniffs zip and xml from the first bytes of a path or IO" do
      zip = build_apple_health_zip(tmp.join("export.zip"))

      expect(described_class.format_of(zip)).to eq(:zip)
      expect(described_class.format_of(apple_health_fixture_path)).to eq(:xml)
      expect(described_class.format_of(StringIO.new("\xEF\xBB\xBF<?xml version=\"1.0\"?>"))).to eq(:xml)
      expect(described_class.format_of(StringIO.new("hello"))).to be_nil
    end

    it "rewinds an IO so it can still be read" do
      io = StringIO.new("<HealthData/>")
      described_class.format_of(io)

      expect(io.read).to eq("<HealthData/>")
    end
  end

  describe ".parse_time" do
    it "parses Apple's timestamp format and returns nil for anything else" do
      expect(described_class.parse_time("2026-11-08 07:12:03 -0500")).to eq(Time.utc(2026, 11, 8, 12, 12, 3))
      expect(described_class.parse_time("yesterday")).to be_nil
      expect(described_class.parse_time(nil)).to be_nil
    end
  end
end
