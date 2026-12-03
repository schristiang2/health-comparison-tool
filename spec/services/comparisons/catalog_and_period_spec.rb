require "rails_helper"

RSpec.describe Comparisons::Catalog do
  it "has a page for every metric plus combined HRV and sleep" do
    expect(described_class.keys).to include("hrv", "sleep", *HealthData::METRICS.keys)
  end

  it "labels series with their measure where measures are mixed" do
    hrv = described_class.fetch("hrv")
    sdnn = Comparisons::Series.new(source: "apple_health", metric: "hrv_sdnn", values: {})

    expect(hrv).to be_multi_measure
    expect(hrv.series_label(sdnn)).to eq("Apple Health (SDNN)")
    expect(described_class.fetch("steps").series_label(sdnn)).to eq("Apple Health")
  end

  it "returns nil for unknown keys" do
    expect(described_class.find("cholesterol")).to be_nil
  end
end

RSpec.describe Comparisons::Period do
  it "accepts the preset ranges and falls back to 30 days" do
    expect(described_class.from_param("7").days).to eq(7)
    expect(described_class.from_param("90").days).to eq(90)
    expect(described_class.from_param("365").days).to eq(30)
    expect(described_class.from_param(nil).days).to eq(30)
  end

  it "ends today, inclusive" do
    today = Date.new(2026, 11, 30)
    expect(described_class.new(7).dates(today:)).to eq(Date.new(2026, 11, 24)..today)
  end
end
