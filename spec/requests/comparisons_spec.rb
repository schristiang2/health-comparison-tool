require "rails_helper"

RSpec.describe "Comparisons" do
  let(:today) { Time.zone.today }

  def record(source, metric, value, date)
    HealthData::Recorder.open(source:) { |r| r.sample(metric:, value:, start_at: date.in_time_zone.change(hour: 8)) }
  end

  def record_sleep(source, date, deep:, rem:, light:)
    HealthData::Recorder.open(source:) do |r|
      r.sleep(start_at: (date - 1).in_time_zone.change(hour: 23), end_at: date.in_time_zone.change(hour: 7),
              deep_minutes: deep, rem_minutes: rem, light_minutes: light, awake_minutes: 20)
    end
  end

  describe "every metric" do
    Comparisons::Catalog.keys.each do |key|
      it "renders /compare/#{key} with and without data" do
        get comparison_path(key)
        expect(response).to have_http_status(:ok)
        expect(response.body).to include("data in the last 30 days")

        entry = Comparisons::Catalog.fetch(key)
        (1..3).each do |ago|
          if entry.sleep?
            record_sleep("whoop", today - ago, deep: 80, rem: 90, light: 250)
            record_sleep("google_health", today - ago, deep: 85, rem: 95, light: 260)
          else
            entry.metrics.each do |metric|
              record("whoop", metric, 10 + ago, today - ago)
              record("google_health", metric, 12 + ago * 2, today - ago)
            end
          end
        end

        get comparison_path(key)
        expect(response).to have_http_status(:ok)
        expect(response.body).to include(entry.label, "How the sources agree", %(data-controller="chart"))
      end
    end
  end

  it "shows the agreement between two sources and the daily values" do
    [ 1, 2, 3 ].each do |ago|
      record("apple_health", "resting_heart_rate", 50 + ago, today - ago)
      record("whoop", "resting_heart_rate", 52 + ago, today - ago)
    end

    get comparison_path("resting_heart_rate", range: 7)

    body = response.body
    expect(body).to include("WHOOP reads 2.0 bpm higher than Apple Health on average.")
    expect(body).to include("−2.0 bpm") # Apple minus WHOOP
    expect(body).to include("1.00") # perfectly correlated
    expect(body).to include("51.0 bpm", "55.0 bpm")
    expect(body).to match(/aria-current="true"[^>]*>7 days</)
  end

  it "explains SDNN vs RMSSD on the HRV page and does not compare them" do
    [ 1, 2, 3 ].each do |ago|
      record("apple_health", "hrv_sdnn", 40 + ago, today - ago)
      record("whoop", "hrv_rmssd", 60 + ago, today - ago)
    end

    get comparison_path("hrv")

    body = response.body
    expect(body).to include("Apple Health (SDNN)", "WHOOP (RMSSD)")
    expect(body).to include("not interchangeable")
    expect(body).to include("SDNN and RMSSD are different statistics")
    expect(body).not_to include("Shared days")
  end

  it "shows total sleep and stage averages on the sleep page" do
    record_sleep("whoop", today - 1, deep: 80, rem: 100, light: 240)
    record_sleep("google_health", today - 1, deep: 90, rem: 100, light: 250)

    get comparison_path("sleep")

    body = response.body
    expect(body).to include("Average night by stage", "Night by night")
    expect(body).to include("7h 00m", "7h 20m")
    expect(body).to include("Fitbit (Google Health) reads 20m higher than WHOOP on average.")
  end

  it "returns 404 for an unknown metric" do
    get "/compare/cholesterol"

    expect(response).to have_http_status(:not_found)
  end
end
