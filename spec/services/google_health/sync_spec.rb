require "rails_helper"

RSpec.describe GoogleHealth::Sync do
  let(:now) { Time.zone.local(2026, 12, 1, 12, 0) }
  let(:connection) { create_google_health_connection(last_synced_at: now - 1.day) }
  let(:client) { GoogleHealth::Client.new(connection, oauth: google_health_oauth, sleeper: ->(_) { }) }

  def sync = described_class.call(connection, client:, now:)

  def sample(metric, on: nil)
    scope = MetricSample.from_source("google_health").for_metric(metric)
    on ? scope.find_by!(start_at: on.in_time_zone) : scope.sole
  end

  def stub_full_api
    stub_google_health_reconcile("daily-resting-heart-rate", "daily_resting_heart_rate")
    stub_google_health_reconcile("daily-heart-rate-variability", "daily_heart_rate_variability")
    stub_google_health_reconcile("daily-oxygen-saturation", "daily_oxygen_saturation")
    stub_google_health_reconcile("daily-respiratory-rate", "daily_respiratory_rate")
    stub_google_health_reconcile("daily-vo2-max", "daily_vo2_max")
    stub_google_health_daily_roll_up("steps", "steps_daily_rollup")
    stub_google_health_daily_roll_up("active-energy-burned", "active_energy_daily_rollup")
    stub_google_health_daily_roll_up("heart-rate", "heart_rate_daily_rollup")
    stub_request(:get, google_health_reconcile_url("sleep"))
      .with(query: hash_excluding("pageToken")).to_return(google_health_response("sleep_page_1"))
    stub_request(:get, google_health_reconcile_url("sleep"))
      .with(query: hash_including("pageToken" => "sleep-page-2")).to_return(google_health_response("sleep_page_2"))
    stub_google_health_reconcile("exercise", "exercise")
  end

  def stub_empty_api
    %w[daily-resting-heart-rate daily-heart-rate-variability daily-oxygen-saturation daily-respiratory-rate
       daily-vo2-max sleep exercise].each { |type| stub_google_health_reconcile(type, "empty_data_points") }
    %w[steps active-energy-burned heart-rate].each { |type| stub_google_health_daily_roll_up(type, "empty_rollup") }
  end

  context "with data for every type" do
    before { stub_full_api }

    it "maps daily resting heart rate (int64 string, bpm) to one sample per civil day" do
      sync

      expect(MetricSample.for_metric("resting_heart_rate").count).to eq(2)
      expect(sample("resting_heart_rate", on: Date.new(2026, 11, 30))).to have_attributes(
        value: 54, unit: "bpm",
        start_at: Time.zone.local(2026, 11, 30), end_at: Time.zone.local(2026, 12, 1)
      )
    end

    it "maps daily HRV to hrv_rmssd in milliseconds, skipping days without an RMSSD average" do
      sync

      hrv = sample("hrv_rmssd")
      expect(hrv.value.to_f).to eq(42.7)
      expect(hrv.unit).to eq("ms")
      expect(hrv.start_at).to eq(Time.zone.local(2026, 11, 30))
      expect(hrv.metadata).to eq("deep_sleep_rmssd_ms" => 48.2)
    end

    it "maps daily SpO2 as a 0-100 percentage with its confidence bounds" do
      sync

      spo2 = sample("oxygen_saturation")
      expect(spo2.value.to_f).to eq(96.4)
      expect(spo2.unit).to eq("%")
      expect(spo2.metadata).to eq("lower_bound" => 94.1, "upper_bound" => 98.0)
    end

    it "maps daily respiratory rate in breaths per minute" do
      sync

      expect(sample("respiratory_rate")).to have_attributes(unit: "breaths/min")
      expect(sample("respiratory_rate").value.to_f).to eq(14.6)
    end

    it "maps daily VO2 max in mL/kg/min with the cardio fitness level" do
      sync

      vo2 = sample("vo2_max")
      expect(vo2.value.to_f).to eq(47.3)
      expect(vo2.unit).to eq("mL/kg/min")
      expect(vo2.metadata).to eq("estimated" => false, "cardio_fitness_level" => "GOOD")
    end

    it "maps daily step totals and skips days the device wasn't worn" do
      sync

      expect(MetricSample.for_metric("steps").order(:start_at).pluck(:value)).to eq([ 8430, 11245 ])
      expect(sample("steps", on: Date.new(2026, 11, 29))).to have_attributes(
        unit: "count", start_at: Time.zone.local(2026, 11, 29), end_at: Time.zone.local(2026, 11, 30)
      )
    end

    it "maps the daily active energy sum in kcal" do
      sync

      expect(sample("active_energy")).to have_attributes(unit: "kcal", start_at: Time.zone.local(2026, 11, 30))
      expect(sample("active_energy").value.to_f).to eq(612.5)
    end

    it "stores heart rate as the daily average with min and max in metadata" do
      sync

      heart_rate = sample("heart_rate")
      expect(heart_rate.value.to_f).to eq(68.4)
      expect(heart_rate.unit).to eq("bpm")
      expect(heart_rate.metadata).to eq("aggregation" => "daily", "min_bpm" => 49.0, "max_bpm" => 162.0)
    end

    it "maps a staged night of sleep, following pagination" do
      sync

      night = SleepSession.find_by!(nap: false)
      expect(night).to have_attributes(
        source: "google_health",
        start_at: Time.utc(2026, 11, 30, 4), end_at: Time.utc(2026, 11, 30, 12),
        deep_minutes: 88, light_minutes: 236, rem_minutes: 108, awake_minutes: 48,
        asleep_minutes: 432, in_bed_minutes: 480
      )
      expect(night.efficiency).to eq(90)
      expect(night.metadata).to include("sleep_type" => "STAGES", "main_sleep" => true, "stages_status" => "SUCCEEDED")
    end

    it "maps a classic nap from its stage segments, flagging it as a nap" do
      sync

      nap = SleepSession.find_by!(nap: true)
      expect(nap).to have_attributes(
        deep_minutes: nil, light_minutes: nil, rem_minutes: nil,
        awake_minutes: 10, asleep_minutes: 35, in_bed_minutes: 45
      )
      expect(nap.efficiency).to eq(78)
    end

    it "maps exercises to workouts, converting millimeters to meters" do
      sync

      run = Workout.find_by!(activity_type: "running")
      expect(run).to have_attributes(
        source: "google_health",
        start_at: Time.utc(2026, 11, 29, 16, 20), end_at: Time.utc(2026, 11, 29, 16, 50)
      )
      expect(run.energy_kcal.to_f).to eq(345.6)
      expect(run.distance_meters.to_f).to eq(5012.34)
      expect(run.average_heart_rate.to_f).to eq(152)
      expect(run.max_heart_rate).to be_nil
      expect(run.metadata).to include(
        "display_name" => "Run", "active_duration_seconds" => 1800.0, "steps" => 4920,
        "elevation_gain_meters" => 23.0, "active_zone_minutes" => 38
      )

      lift = Workout.find_by!(activity_type: "strength_training")
      expect(lift.distance_meters).to be_nil
      expect(lift.energy_kcal.to_f).to eq(210)
    end

    it "records the run and moves last_synced_at forward" do
      run = sync

      expect(run).to have_attributes(source: "google_health", origin: "api_sync", status: "succeeded",
                                     records_seen: 14, records_imported: 14)
      expect(connection.reload).to have_attributes(last_synced_at: now, status: "connected", last_error: nil)
    end

    it "is idempotent when the same days are synced again" do
      2.times { sync }

      expect(MetricSample.count).to eq(10)
      expect(SleepSession.count).to eq(2)
      expect(Workout.count).to eq(2)
      expect(ImportRun.where(status: "succeeded").count).to eq(2)
    end

    it "updates a record in place when the API re-sends it with a new value" do
      sync
      stub_request(:get, google_health_reconcile_url("daily-resting-heart-rate")).to_return(
        status: 200, headers: GoogleHealthHelpers::JSON_HEADERS,
        body: { dataPoints: [ { dailyRestingHeartRate: { date: { year: 2026, month: 11, day: 30 }, beatsPerMinute: "53" } } ] }.to_json
      )

      sync

      expect(sample("resting_heart_rate", on: Date.new(2026, 11, 30)).value).to eq(53)
    end
  end

  it "asks for each daily type by civil date over the window, with a 3-day overlap" do
    stub_empty_api

    sync

    expected_filter = 'daily_resting_heart_rate.date >= "2026-11-27" AND daily_resting_heart_rate.date < "2026-12-02"'
    expect(a_request(:get, google_health_reconcile_url("daily-resting-heart-rate"))
      .with(query: hash_including("filter" => expected_filter))).to have_been_made
    expect(a_request(:get, google_health_reconcile_url("sleep"))
      .with(query: hash_including(
        "filter" => 'sleep.interval.civil_end_time >= "2026-11-27T00:00:00" AND ' \
                    'sleep.interval.civil_end_time < "2026-12-02T00:00:00"',
        "pageSize" => "25"
      ))).to have_been_made
  end

  it "looks back 90 days on the first sync, chunking heart-rate rollups into 14-day ranges" do
    connection.update!(last_synced_at: nil)
    stub_empty_api

    sync

    expect(a_request(:post, google_health_daily_roll_up_url("heart-rate"))).to have_been_made.times(7)
    expect(a_request(:post, google_health_daily_roll_up_url("steps"))).to have_been_made.times(2)
    expect(a_request(:post, google_health_daily_roll_up_url("steps"))
      .with(body: hash_including("range" => hash_including("start" => hash_including(
        "date" => { "year" => 2026, "month" => 9, "day" => 2 }
      ))))).to have_been_made
  end

  it "skips data types whose scope the user didn't grant" do
    connection.update!(scopes: GoogleHealth::Scopes::SLEEP)
    stub_google_health_reconcile("sleep", "empty_data_points")

    run = sync

    expect(run).to be_succeeded
    expect(a_request(:get, google_health_reconcile_url("sleep"))).to have_been_made
    # Any other request would hit WebMock's disabled network and fail the spec.
  end

  it "marks the connection needs_reauth when the tokens no longer work" do
    connection.update!(expires_at: 1.minute.ago)
    stub_google_token("token_invalid_grant", status: 400)

    run = sync

    expect(run).to be_failed
    expect(run.error_message).to match(/Connect Google Health again/)
    expect(connection.reload).to be_needs_reauth
    expect(connection.last_synced_at).to eq(now - 1.day)
  end

  it "explains how to link Fitbit when the account isn't linked to Google Health" do
    stub_request(:get, google_health_reconcile_url("daily-resting-heart-rate"))
      .to_return(google_health_response("error_account_not_linked", status: 400))

    run = sync

    expect(run).to be_failed
    expect(connection.reload).to have_attributes(status: "error")
    expect(connection.last_error).to include("Open the Google Health app")
  end
end
