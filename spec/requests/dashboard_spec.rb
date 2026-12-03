require "rails_helper"

RSpec.describe "Dashboard" do
  let(:today) { Time.zone.today }

  def record(source, metric, value, date: today - 1)
    HealthData::Recorder.open(source:) { |r| r.sample(metric:, value:, start_at: date.in_time_zone.change(hour: 8)) }
  end

  context "with no data" do
    it "explains how to get data in" do
      get root_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("No health data yet")
      expect(response.body).to include(%(href="#{new_import_path}"), %(href="#{connections_path}"))
      expect(response.body).to include("bin/rails db:seed")
      expect(response.body).not_to include(%(data-controller="chart"))
    end
  end

  context "with data" do
    before do
      record("apple_health", "resting_heart_rate", 51)
      record("whoop", "resting_heart_rate", 53.4)
      record("whoop", "hrv_rmssd", 64)
      record("apple_health", "hrv_sdnn", 48)
      record("google_health", "steps", 9_120)
    end

    it "shows a card per key metric with the latest value from each source" do
      get root_path

      expect(response).to have_http_status(:ok)
      body = response.body
      expect(body).to include("Resting heart rate", "Heart rate variability", "Sleep", "Steps")
      expect(body).to include("51.0 bpm", "53.4 bpm", "9,120 steps")
      expect(body).to include("Apple Health (SDNN)", "WHOOP (RMSSD)")
      expect(body).to include(%(data-controller="chart"))
      expect(body).to include(%(href="#{comparison_path("resting_heart_rate")}"))
    end

    it "hides WHOOP-only cards when there is no WHOOP score data" do
      get root_path

      expect(response.body).not_to include("Recovery score", "Day strain")
    end

    it "shows recovery and strain when present" do
      record("whoop", "recovery_score", 71)
      record("whoop", "day_strain", 12.3)

      get root_path

      expect(response.body).to include("Recovery score", "71%", "Day strain", "12.3")
    end

    it "honours the range picker" do
      record("whoop", "resting_heart_rate", 49, date: today - 20)

      get root_path(range: 7)
      expect(response.body).to match(/aria-current="true"[^>]*>7 days</)
      expect(response.body).not_to include("49.0 bpm")
      expect(response.body).to include(%(href="#{comparison_path("steps", range: 7)}"))
    end

    it "falls back to 30 days for an unsupported range" do
      get root_path(range: 1000)

      expect(response).to have_http_status(:ok)
      expect(response.body).to match(/aria-current="true"[^>]*>30 days</)
    end
  end
end
