require "rails_helper"

RSpec.describe ComparisonsHelper do
  let(:steps) { Comparisons::Catalog.fetch("steps") }
  let(:rhr) { Comparisons::Catalog.fetch("resting_heart_rate") }
  let(:sleep_entry) { Comparisons::Catalog.fetch("sleep") }
  let(:recovery) { Comparisons::Catalog.fetch("recovery_score") }

  describe "#format_metric_value" do
    it "formats with the metric's precision and unit" do
      expect(helper.format_metric_value(8412.4, steps)).to eq("8,412 steps")
      expect(helper.format_metric_value(52.26, rhr)).to eq("52.3 bpm")
      expect(helper.format_metric_value(64, recovery)).to eq("64%")
      expect(helper.format_metric_value(452, sleep_entry)).to eq("7h 32m")
      expect(helper.format_metric_value(nil, rhr)).to eq("—")
    end
  end

  it "formats signed differences" do
    expect(helper.format_metric_difference(-1.94, rhr)).to eq("−1.9 bpm")
    expect(helper.format_metric_difference(25, sleep_entry)).to eq("+25m")
  end

  describe "#chart_data" do
    it "aligns each source to every day in the period, with nil for gaps" do
      today = Date.new(2026, 11, 30)
      report = instance_double(
        Comparisons::Report,
        entry: sleep_entry, dates: (today - 2)..today,
        series: [ Comparisons::Series.new(source: "whoop", metric: "sleep", values: { today - 2 => 450.0, today => 390.0 }) ]
      )

      data = helper.chart_data(report)

      expect(data[:labels]).to eq([ "Nov 28", "Nov 29", "Nov 30" ])
      expect(data[:unit]).to eq("hours")
      expect(data[:datasets].sole).to include(label: "WHOOP", source: "whoop", dashed: false, values: [ 7.5, nil, 6.5 ])
    end
  end
end
