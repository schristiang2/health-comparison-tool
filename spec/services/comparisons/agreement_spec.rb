require "rails_helper"

RSpec.describe Comparisons::Agreement do
  let(:day) { Date.new(2026, 11, 1) }

  def series(source, values, metric: "resting_heart_rate")
    Comparisons::Series.new(source:, metric:, values: values.each_with_index.to_h { |v, i| [ day + i, v.to_f ] })
  end

  it "computes the mean difference, mean absolute difference and correlation on shared days" do
    a = series("apple_health", [ 52, 54, 50 ])
    b = series("whoop", [ 50, 55, 47 ])

    pair = described_class.new([ a, b ]).pairs.sole

    expect(pair.a).to eq(a)
    expect(pair.b).to eq(b)
    expect(pair.days).to eq(3)
    expect(pair.mean_difference).to be_within(1e-9).of(4.0 / 3) # (2 - 1 + 3) / 3
    expect(pair.mean_absolute_difference).to be_within(1e-9).of(2.0) # (2 + 1 + 3) / 3
    expect(pair.correlation).to be_within(1e-6).of(0.989743)
  end

  it "ignores days only one source has" do
    a = Comparisons::Series.new(source: "apple_health", metric: "steps",
                                values: { day => 100.0, day + 1 => 200.0, day + 2 => 300.0, day + 3 => 999.0 })
    b = Comparisons::Series.new(source: "google_health", metric: "steps",
                                values: { day => 110.0, day + 1 => 210.0, day + 2 => 310.0, day + 5 => 1.0 })

    pair = described_class.new([ a, b ]).pairs.sole

    expect(pair.days).to eq(3)
    expect(pair.mean_difference).to eq(-10.0)
    expect(pair.correlation).to be_within(1e-9).of(1.0)
  end

  it "reports perfect disagreement as -1" do
    pair = described_class.new([ series("apple_health", [ 1, 2, 3 ]), series("whoop", [ 3, 2, 1 ]) ]).pairs.sole

    expect(pair.correlation).to be_within(1e-9).of(-1.0)
  end

  it "leaves correlation undefined with fewer than three shared days" do
    pair = described_class.new([ series("apple_health", [ 52, 54 ]), series("whoop", [ 50, 55 ]) ]).pairs.sole

    expect(pair.days).to eq(2)
    expect(pair.mean_difference).to eq(0.5)
    expect(pair.correlation).to be_nil
  end

  it "leaves correlation undefined when one source never varies" do
    pair = described_class.new([ series("apple_health", [ 50, 50, 50 ]), series("whoop", [ 49, 52, 51 ]) ]).pairs.sole

    expect(pair.correlation).to be_nil
  end

  it "reports a pair with no shared days without statistics" do
    a = Comparisons::Series.new(source: "apple_health", metric: "steps", values: { day => 1.0 })
    b = Comparisons::Series.new(source: "whoop", metric: "steps", values: { day + 1 => 1.0 })

    pair = described_class.new([ a, b ]).pairs.sole

    expect(pair).not_to be_overlapping
    expect(pair).to have_attributes(days: 0, mean_difference: nil, mean_absolute_difference: nil, correlation: nil)
  end

  it "compares every pair of sources" do
    pairs = described_class.new([
      series("apple_health", [ 1, 2, 3 ]), series("whoop", [ 1, 2, 3 ]), series("google_health", [ 1, 2, 3 ])
    ]).pairs

    expect(pairs.map { |p| [ p.a.source, p.b.source ] })
      .to eq([ %w[apple_health whoop], %w[apple_health google_health], %w[whoop google_health] ])
  end

  it "never compares Apple's SDNN with RMSSD" do
    sdnn = series("apple_health", [ 40, 45, 42 ], metric: "hrv_sdnn")
    whoop = series("whoop", [ 60, 66, 61 ], metric: "hrv_rmssd")
    fitbit = series("google_health", [ 55, 63, 58 ], metric: "hrv_rmssd")

    expect(described_class.new([ sdnn, whoop ]).pairs).to be_empty

    pairs = described_class.new([ sdnn, whoop, fitbit ]).pairs
    expect(pairs.map { |p| [ p.a.source, p.b.source ] }).to eq([ %w[whoop google_health] ])
  end

  it "lists the days where at least two comparable sources have a value" do
    a = Comparisons::Series.new(source: "whoop", metric: "hrv_rmssd", values: { day => 1.0, day + 1 => 1.0 })
    b = Comparisons::Series.new(source: "google_health", metric: "hrv_rmssd", values: { day + 1 => 1.0, day + 2 => 1.0 })
    c = Comparisons::Series.new(source: "apple_health", metric: "hrv_sdnn", values: { day => 1.0, day + 2 => 1.0 })

    expect(described_class.new([ a, b, c ]).overlapping_dates).to eq([ day + 1 ])
  end
end
