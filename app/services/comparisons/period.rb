module Comparisons
  # The date range a page covers: the last N calendar days in the app time
  # zone, ending today. Built from the ?range= query param.
  class Period
    PRESETS = [ 7, 30, 90 ].freeze
    DEFAULT_DAYS = 30

    def self.from_param(value)
      days = value.to_i
      new(PRESETS.include?(days) ? days : DEFAULT_DAYS)
    end

    attr_reader :days

    def initialize(days = DEFAULT_DAYS)
      @days = days
    end

    def dates(today: Time.zone.today) = (today - (days - 1))..today

    def default? = days == DEFAULT_DAYS

    def ==(other) = other.is_a?(Period) && other.days == days
  end
end
