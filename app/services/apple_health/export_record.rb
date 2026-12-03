module AppleHealth
  # One <Record> element from export.xml.
  #
  # `value` stays a string because category records (such as sleep) carry
  # symbolic values like "HKCategoryValueSleepAnalysisAsleepREM". Quantity
  # records read it through #numeric_value.
  #
  # Times keep the UTC offset Apple wrote, so #start_at.hour and #local_date
  # are in the wearer's local time when the reading was taken.
  ExportRecord = Data.define(:type, :value, :unit, :source_name, :start_at, :end_at) do
    def numeric_value = Float(value, exception: false)

    def local_date = start_at.to_date
  end
end
