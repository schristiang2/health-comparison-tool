class DashboardController < ApplicationController
  # Cards shown on the dashboard, in order. Optional ones only appear when the
  # period has data for them (recovery and strain exist only for WHOOP users).
  CARDS = %w[resting_heart_rate hrv sleep steps recovery_score day_strain].freeze
  OPTIONAL_CARDS = %w[recovery_score day_strain].freeze

  def show
    @period = Comparisons::Period.from_param(params[:range])
    @any_data = MetricSample.exists? || SleepSession.exists?
    return unless @any_data

    @reports = CARDS
      .map { |key| Comparisons::Report.new(Comparisons::Catalog.fetch(key), @period) }
      .reject { |report| OPTIONAL_CARDS.include?(report.key) && report.empty? }
  end
end
