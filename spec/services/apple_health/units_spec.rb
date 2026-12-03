require "rails_helper"

RSpec.describe AppleHealth::Units do
  it "converts energy to kilocalories" do
    expect(described_class.kilocalories(41.84, "kJ")).to eq(10.0)
    expect(described_class.kilocalories(250, "Cal")).to eq(250.0)
    expect(described_class.kilocalories(250, "kcal")).to eq(250.0)
  end

  it "converts distance to meters" do
    expect(described_class.meters(5, "km")).to eq(5000.0)
    expect(described_class.meters(1, "mi")).to eq(1609.344)
  end

  it "converts durations to minutes" do
    expect(described_class.minutes(90, "s")).to eq(1.5)
    expect(described_class.minutes(1.5, "hr")).to eq(90.0)
  end

  it "turns Apple's 0-1 oxygen saturation fraction into a percentage" do
    expect(described_class.percent(0.97, "%")).to eq(97.0)
    expect(described_class.percent(98, "%")).to eq(98)
  end

  it "returns nil for unknown units and missing values" do
    expect(described_class.kilocalories(10, "BTU")).to be_nil
    expect(described_class.meters(nil, "km")).to be_nil
    expect(described_class.percent(nil, "%")).to be_nil
  end
end
