module GoogleHealth
  module Importers
    # An importer pulls one family of data types for a SyncWindow and hands
    # rows to the HealthData::Recorder. Data types whose scope the user did
    # not grant are skipped rather than failing the whole sync.
    class Base
      def self.call(...) = new(...).call

      def initialize(client:, recorder:, window:, granted_scopes:)
        @client = client
        @recorder = recorder
        @window = window
        @granted_scopes = granted_scopes
      end

      def call = raise(NotImplementedError)

      private

      attr_reader :client, :recorder, :window

      def granted?(scope) = @granted_scopes.include?(scope)

      def parse_time(value) = value.presence && Time.zone.iso8601(value)

      # int64 fields arrive as JSON strings ("52"); doubles as numbers.
      def number(value)
        return if value.nil? || value == ""

        Float(value)
      end

      # Civil date-time filters use ISO 8601 without an offset.
      # https://developers.google.com/health/reference/rest/v4/users.dataTypes.dataPoints/list
      def civil_time(date) = date.strftime("%Y-%m-%dT00:00:00")
    end
  end
end
