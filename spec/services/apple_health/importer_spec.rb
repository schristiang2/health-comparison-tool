require "rails_helper"

RSpec.describe AppleHealth::Importer do
  let(:tmp) { Pathname.new(Dir.mktmpdir) }

  after { FileUtils.rm_rf(tmp) }

  def import(path = apple_health_fixture_path, **options)
    described_class.new(path, **options).call
  end

  def samples(metric, device: "Test Watch")
    MetricSample.from_source("apple_health").for_metric(metric).where(device:).order(:start_at)
  end

  # Fixture times are US Eastern standard time.
  def local(string) = Time.new("#{string}:00 -0500")

  it "counts what it read, imported and skipped" do
    result = import

    expect(result).to have_attributes(seen: 33, imported: 31, skipped: 2)
    expect(result.to_counts).to eq(records_seen: 33, records_imported: 31, records_skipped: 2)
  end

  describe "point readings" do
    before { import }

    it "stores one sample per reading, normalized to HealthData units" do
      expect(samples("resting_heart_rate").sole).to have_attributes(value: 52, unit: "bpm", source: "apple_health")
      expect(samples("hrv_sdnn").sole).to have_attributes(value: 41.2, unit: "ms")
      expect(samples("respiratory_rate").sole).to have_attributes(value: 14.5, unit: "breaths/min")
      expect(samples("vo2_max").sole).to have_attributes(value: 45.3, unit: "mL/kg/min")
    end

    it "stores blood oxygen as a percentage rather than Apple's 0-1 fraction" do
      expect(samples("oxygen_saturation").sole).to have_attributes(value: 97, unit: "%")
    end

    it "keeps the reading's time span" do
      expect(samples("resting_heart_rate").sole).to have_attributes(
        start_at: local("2026-11-08 00:05"), end_at: local("2026-11-08 23:55")
      )
    end
  end

  describe "heart rate" do
    it "stores hourly averages with the range in metadata" do
      import

      expect(samples("heart_rate").map { |s| [ s.start_at, s.end_at, s.value ] }).to eq([
        [ local("2026-11-08 07:00"), local("2026-11-08 08:00"), 70 ],
        [ local("2026-11-08 08:00"), local("2026-11-08 09:00"), 90 ]
      ])
      expect(samples("heart_rate").first.metadata).to eq("readings" => 3, "min" => 60.0, "max" => 80.0)
    end

    it "can be left out entirely" do
      result = import(heart_rate: :skip)

      expect(samples("heart_rate")).to be_empty
      expect(result).to have_attributes(imported: 27, skipped: 6)
    end
  end

  describe "steps and active energy" do
    before { import }

    it "sums step fragments into one daily total per device" do
      expect(samples("steps").map { |s| [ s.start_at, s.value ] }).to eq([
        [ local("2025-12-31 00:00"), 777 ],
        [ local("2026-11-08 00:00"), 1000 ],
        [ local("2026-11-09 00:00"), 500 ]
      ])
      expect(samples("steps", device: "Test iPhone").sole).to have_attributes(value: 1000, end_at: local("2026-11-09 00:00"))
    end

    it "sums active energy per day in kcal, converting kJ readings" do
      expect(samples("active_energy").sole).to have_attributes(value: 40.5, unit: "kcal", start_at: local("2026-11-08 00:00"))
    end
  end

  describe "sleep" do
    before { import }

    let(:watch_sessions) { SleepSession.from_source("apple_health").where(device: "Test Watch").order(:start_at) }

    it "groups the watch's stage segments into one night with per-stage minutes" do
      expect(watch_sessions.main_sleep.sole).to have_attributes(
        start_at: local("2026-11-07 22:50"),
        end_at: local("2026-11-08 06:00"),
        deep_minutes: 60,
        rem_minutes: 90,
        light_minutes: 260,
        awake_minutes: 20,
        asleep_minutes: 410,
        in_bed_minutes: 430,
        nap: false
      )
    end

    it "starts a new session after a long gap and marks short daytime sleep as a nap" do
      expect(watch_sessions.where(nap: true).sole).to have_attributes(
        start_at: local("2026-11-08 14:00"), asleep_minutes: 40, deep_minutes: nil, light_minutes: nil
      )
    end

    it "keeps each source's sessions separate" do
      expect(SleepSession.find_by!(device: "Test iPhone")).to have_attributes(
        start_at: local("2026-11-07 22:30"), in_bed_minutes: 465, asleep_minutes: nil, nap: false
      )
    end
  end

  describe "workouts" do
    before { import }

    def workout(activity_type) = Workout.from_source("apple_health").find_by!(activity_type:)

    it "maps workouts with totals given as attributes" do
      expect(workout("running")).to have_attributes(
        start_at: local("2026-11-08 07:00"), end_at: local("2026-11-08 07:30"),
        energy_kcal: 300, distance_meters: 5000, device: "Test Watch"
      )
      expect(workout("running").metadata).to include("duration_minutes" => 30.0)
    end

    it "maps workouts with totals in WorkoutStatistics, converting units" do
      expect(workout("cycling")).to have_attributes(
        energy_kcal: 500, distance_meters: 20_116.8, average_heart_rate: 141.5, max_heart_rate: 168
      )
    end

    it "maps workouts without any totals" do
      expect(workout("hiit")).to have_attributes(energy_kcal: nil, distance_meters: nil)
    end
  end

  it "reads the Health app's export.zip the same way" do
    result = import(build_apple_health_zip(tmp.join("export.zip")))

    expect(result).to have_attributes(seen: 33, imported: 31, skipped: 2)
    expect(samples("steps").count).to eq(3)
  end

  describe "re-importing" do
    it "does not duplicate anything" do
      import
      expect { import }.not_to change { [ MetricSample.count, SleepSession.count, Workout.count ] }
    end

    it "updates a daily total in place when a newer export has more readings for that day" do
      morning = write_apple_health_xml(tmp.join("morning.xml"), <<~XML)
        <Record type="HKQuantityTypeIdentifierStepCount" sourceName="Test Watch" unit="count" startDate="2026-11-05 08:00:00 -0500" endDate="2026-11-05 08:10:00 -0500" value="300"/>
      XML
      evening = write_apple_health_xml(tmp.join("evening.xml"), <<~XML)
        <Record type="HKQuantityTypeIdentifierStepCount" sourceName="Test Watch" unit="count" startDate="2026-11-05 08:00:00 -0500" endDate="2026-11-05 08:10:00 -0500" value="300"/>
        <Record type="HKQuantityTypeIdentifierStepCount" sourceName="Test Watch" unit="count" startDate="2026-11-05 19:00:00 -0500" endDate="2026-11-05 19:10:00 -0500" value="900"/>
      XML

      import(morning)
      import(evening)

      expect(samples("steps").sole.value).to eq(1200)
    end
  end

  describe "since:" do
    it "skips records from before the cutoff day" do
      result = import(since: Date.new(2026, 1, 1))

      expect(result).to have_attributes(seen: 33, imported: 30, skipped: 3)
      expect(samples("steps").pluck(:value)).to eq([ 1000, 500 ])
    end

    it "filters sleep by the session's start, so nights are never split" do
      result = import(since: Date.new(2026, 11, 9))

      expect(SleepSession.count).to eq(0)
      expect(Workout.pluck(:activity_type)).to contain_exactly("cycling", "hiit")
      expect(samples("steps").pluck(:value)).to eq([ 500 ])
      expect(result.imported + result.skipped).to eq(result.seen)
    end
  end

  it "reports progress every progress_interval records" do
    progress = []
    import(progress_interval: 10, on_progress: ->(counts) { progress << counts.seen })

    expect(progress).to eq([ 10, 20, 30 ])
  end

  it "rejects unknown heart rate modes" do
    expect { described_class.new(apple_health_fixture_path, heart_rate: :raw) }.to raise_error(ArgumentError)
  end
end
