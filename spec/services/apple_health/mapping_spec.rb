require "rails_helper"

RSpec.describe AppleHealth::Mapping do
  it "maps every quantity type onto a known HealthData metric and unit converter" do
    described_class::QUANTITIES.each_value do |rule|
      expect(HealthData::METRICS).to have_key(rule.metric)
      expect(AppleHealth::Units).to respond_to(rule.conversion)
    end
  end

  it "maps sleep values to stages" do
    expect(described_class.sleep_stage("HKCategoryValueSleepAnalysisAsleepCore")).to eq(:core)
    expect(described_class.sleep_stage("HKCategoryValueSleepAnalysisAsleep")).to eq(:unspecified)
    expect(described_class.sleep_stage("HKCategoryValueSleepAnalysisSomethingNew")).to be_nil
  end

  it "turns workout activity types into snake_case names" do
    expect(described_class.activity_type("HKWorkoutActivityTypeRunning")).to eq("running")
    expect(described_class.activity_type("HKWorkoutActivityTypeCrossCountrySkiing")).to eq("cross_country_skiing")
    expect(described_class.activity_type("HKWorkoutActivityTypeHighIntensityIntervalTraining")).to eq("hiit")
  end
end
