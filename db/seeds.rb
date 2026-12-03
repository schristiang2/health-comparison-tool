# Demo data: 120 days of plausible readings from Apple Health, WHOOP and
# Fitbit (Google Health) so every page has something to show.
#
#   bin/rails db:seed
#
# Safe to run repeatedly: rows are written through HealthData::Recorder with
# stable external IDs, so a re-run updates in place instead of duplicating.
# A fixed random seed keeps the numbers the same from run to run.
#
# The model: one "true" physiology per day (resting HR, HRV, sleep, steps),
# then each device reads it with its own bias and noise, and sometimes not at
# all (watch on the charger, ring left at home).
class DemoHealthData
  DAYS = 120
  SEED = 20_261_203

  # Per-device offset from the truth and how noisy each reading is.
  BIAS = {
    "apple_health" => { resting_heart_rate: -2.0, sleep_minutes: -8, steps: 1.00 },
    "whoop" => { resting_heart_rate: 0.0, sleep_minutes: 0, hrv_rmssd: 3.0 },
    "google_health" => { resting_heart_rate: 1.0, sleep_minutes: 18, steps: 1.06, hrv_rmssd: -4.0 }
  }.freeze

  # Chance a source has no data for a given day.
  MISSING = { "apple_health" => 0.06, "whoop" => 0.04, "google_health" => 0.07 }.freeze

  # external_user_id of the demo connections; demo:clear deletes rows with it.
  DEMO_USER_ID = "demo-user".freeze

  DEVICES = { "apple_health" => "Apple Watch Series 10", "whoop" => "WHOOP 5.0", "google_health" => "Fitbit Charge 6" }.freeze

  # Long walks on Saturdays, lazy Sundays (keyed by Date#wday).
  BASE_STEPS = { 6 => 12_500, 0 => 6_500 }.freeze

  Day = Struct.new(:date, :resting_heart_rate, :hrv_rmssd, :sleep_minutes, :steps, :worked_out, keyword_init: true)

  def initialize(today: Time.zone.today)
    @today = today
    @random = Random.new(SEED)
  end

  def seed!
    days = build_truth
    HealthData::SOURCES.each_key do |source|
      HealthData::Recorder.open(source:) { |recorder| days.each { |day| record_day(recorder, source, day) } }
    end
    seed_import_runs
    seed_connections
    days.size
  end

  private

  def build_truth
    (0...DAYS).map do |i|
      date = @today - (DAYS - 1 - i)
      progress = i.fdiv(DAYS - 1)
      weekend = date.saturday? || date.sunday?
      worked_out = date.tuesday? || date.thursday? || date.saturday?

      # Fitness improves slowly; a weekly rhythm and daily noise sit on top.
      resting = 56.0 - 2.5 * progress + 0.8 * Math.sin(i / 3.5) + gaussian(1.0)
      hrv = 58.0 + 9.0 * progress - 2.2 * (resting - 56.0) + gaussian(4.0)
      sleep = 430 + (weekend ? 25 : 0) + gaussian(30)
      steps = BASE_STEPS.fetch(date.wday, 8_800) + (worked_out ? 4_000 : 0) + gaussian(1_700)

      Day.new(date:, resting_heart_rate: resting, hrv_rmssd: hrv.clamp(25, 120),
              sleep_minutes: sleep.clamp(300, 560), steps: steps.clamp(1_500, 30_000).round, worked_out:)
    end
  end

  def record_day(recorder, source, day)
    return if @random.rand < MISSING.fetch(source)
    return if source == "whoop" && (60..62).cover?(@today - day.date) # a few days on the charger

    record_heart(recorder, source, day)
    record_activity(recorder, source, day)
    record_sleep(recorder, source, day)
    record_whoop_scores(recorder, day) if source == "whoop"
    record_workout(recorder, source, day) if day.worked_out && (@today - day.date) < 35
  end

  def record_heart(recorder, source, day)
    morning = at(day.date, 7, 15)
    rhr = day.resting_heart_rate + BIAS.dig(source, :resting_heart_rate) + gaussian(source == "whoop" ? 0.7 : 1.1)
    sample(recorder, source, day, "resting_heart_rate", rhr.round(1), morning)

    if source == "apple_health"
      # Apple takes a few SDNN spot readings through the day; the page averages them.
      @random.rand(1..3).times do |n|
        sdnn = day.hrv_rmssd * 0.78 + gaussian(6.0)
        sample(recorder, source, day, "hrv_sdnn", sdnn.round(1), at(day.date, 9 + n * 4, 10), suffix: n)
      end
    else
      rmssd = day.hrv_rmssd + BIAS.dig(source, :hrv_rmssd) + gaussian(source == "whoop" ? 3.0 : 4.5)
      sample(recorder, source, day, "hrv_rmssd", rmssd.round(1), morning)
      sample(recorder, source, day, "respiratory_rate", (15.2 + gaussian(0.4)).round(1), morning)
    end
  end

  def record_activity(recorder, source, day)
    return if source == "whoop" # WHOOP reports strain rather than steps

    steps = day.steps * BIAS.dig(source, :steps) + gaussian(500)
    # Several partial-day samples, as real exports have; the page sums them.
    [ [ 0.35, 9 ], [ 0.40, 14 ], [ 0.25, 19 ] ].each_with_index do |(share, hour), n|
      sample(recorder, source, day, "steps", (steps * share).round, at(day.date, hour), suffix: n)
    end

    energy = day.steps * 0.042 + (day.worked_out ? 420 : 0) + gaussian(40)
    sample(recorder, source, day, "active_energy", energy.round, at(day.date, 21))
  end

  def record_sleep(recorder, source, day)
    asleep = (day.sleep_minutes + BIAS.dig(source, :sleep_minutes) + gaussian(12)).round
    deep = (asleep * (0.16 + gaussian(0.02))).round
    rem = (asleep * (0.22 + gaussian(0.025))).round
    awake = (25 + gaussian(8)).round.clamp(5, 70)
    bedtime = at(day.date - 1, 23, 0) + gaussian(25).minutes

    recorder.sleep(
      start_at: bedtime, end_at: bedtime + (asleep + awake).minutes,
      deep_minutes: deep, rem_minutes: rem, light_minutes: asleep - deep - rem, awake_minutes: awake,
      in_bed_minutes: asleep + awake, efficiency: (100.0 * asleep / (asleep + awake)).round(1),
      device: DEVICES.fetch(source), external_id: "demo:#{source}:sleep:#{day.date}", metadata: { demo: true }
    )

    return unless source == "whoop" && day.date.sunday?

    nap_start = at(day.date, 14, 30)
    recorder.sleep(start_at: nap_start, end_at: nap_start + 25.minutes, asleep_minutes: 22, nap: true,
                   device: DEVICES.fetch(source), external_id: "demo:whoop:nap:#{day.date}", metadata: { demo: true })
  end

  def record_whoop_scores(recorder, day)
    recovery = 55 + (day.hrv_rmssd - 62) * 1.5 - (day.resting_heart_rate - 55) * 3 + (day.sleep_minutes - 440) / 6.0 + gaussian(6)
    strain = 7.5 + day.steps / 2_500.0 + (day.worked_out ? 3.5 : 0) + gaussian(1.0)

    sample(recorder, "whoop", day, "recovery_score", recovery.clamp(5, 99).round, at(day.date, 7, 20))
    # Strain builds through the day; the page shows the last value.
    sample(recorder, "whoop", day, "day_strain", (strain * 0.5).round(1), at(day.date, 13), suffix: "midday")
    sample(recorder, "whoop", day, "day_strain", strain.clamp(0, 21).round(1), at(day.date, 22), suffix: "end")
  end

  def record_workout(recorder, source, day)
    start = at(day.date, day.date.saturday? ? 9 : 18, 30) + @random.rand(-2..2).minutes
    duration = day.date.saturday? ? 62 : 41
    recorder.workout(
      activity_type: "running", start_at: start, end_at: start + duration.minutes,
      energy_kcal: (duration * 10.5 + gaussian(25)).round(1),
      distance_meters: (duration * 175 + gaussian(150)).round,
      average_heart_rate: (148 + gaussian(3)).round, max_heart_rate: (172 + gaussian(4)).round,
      strain: (source == "whoop" ? (11.5 + gaussian(1.2)).round(1) : nil),
      device: DEVICES.fetch(source), external_id: "demo:#{source}:run:#{day.date}", metadata: { demo: true }
    )
  end

  def sample(recorder, source, day, metric, value, time, suffix: nil)
    recorder.sample(
      metric:, value:, start_at: time, end_at: time, device: DEVICES.fetch(source),
      external_id: [ "demo", source, metric, day.date, suffix ].compact.join(":"), metadata: { demo: true }
    )
  end

  def seed_import_runs
    now = Time.current
    [
      { source: "apple_health", origin: "upload", filename: "export.zip (demo)", status: "succeeded",
        started_at: now - 2.days, records_seen: 48_210, records_imported: 47_902, records_skipped: 308 },
      { source: "apple_health", origin: "drop_folder", filename: "export-old.xml (demo)", status: "failed",
        started_at: now - 9.days, error_message: "Demo: not a valid Apple Health export" },
      { source: "whoop", origin: "api_sync", filename: nil, status: "succeeded",
        started_at: now - 40.minutes, records_seen: 112, records_imported: 112 },
      { source: "google_health", origin: "api_sync", filename: nil, status: "succeeded",
        started_at: now - 55.minutes, records_seen: 96, records_imported: 94, records_skipped: 2 }
    ].each do |attrs|
      run = ImportRun.find_or_initialize_by(attrs.slice(:source, :origin, :filename))
      run.update!(attrs.merge(finished_at: attrs[:started_at] + 45.seconds))
    end
  end

  # Demo OAuth connections so the Sources page shows WHOOP and Fitbit as
  # connected. The tokens are placeholders; syncing with them fails with an
  # auth error. A real connection for a provider is never overwritten.
  def seed_connections
    whoop_scopes = "read:recovery read:sleep read:cycles read:workout"
    seed_connection("whoop", scopes: whoop_scopes, last_synced_at: 40.minutes.ago)
    seed_connection("google_health", scopes: GoogleHealth::Scopes::REQUESTED.join(" "), last_synced_at: 55.minutes.ago)
  end

  def seed_connection(provider, scopes:, last_synced_at:)
    connection = Connection.find_or_initialize_by(provider:)
    return if connection.persisted? && connection.external_user_id != DEMO_USER_ID

    connection.assign_attributes(
      external_user_id: DEMO_USER_ID, status: "connected", scopes:,
      last_synced_at:, last_error: nil, expires_at: 1.hour.from_now
    )

    begin
      connection.update!(access_token: "DEMO-NOT-A-REAL-TOKEN", refresh_token: "DEMO-NOT-A-REAL-REFRESH-TOKEN")
    rescue ActiveRecord::Encryption::Errors::Configuration
      # Encryption keys are not set up (see .env.example); keep the row, skip the tokens.
      connection.assign_attributes(access_token: nil, refresh_token: nil)
      connection.save!
    end
  end

  def at(date, hour, minute = 0) = Time.zone.local(date.year, date.month, date.day, hour, minute)

  # Normally distributed noise (Box-Muller) from the seeded generator.
  def gaussian(standard_deviation)
    u1 = 1.0 - @random.rand
    u2 = @random.rand
    standard_deviation * Math.sqrt(-2.0 * Math.log(u1)) * Math.cos(2 * Math::PI * u2)
  end
end

days = DemoHealthData.new.seed!
puts "Seeded #{days} days of demo data for #{HealthData::SOURCES.values.to_sentence}."
