module Whoop
  module Mappers
    # Turns one WHOOP API record into rows on a HealthData::Recorder.
    #
    # Only SCORED records are recorded. WHOOP sends `score` only when
    # score_state is SCORED; PENDING_SCORE records get picked up by a later
    # sync (Whoop::Sync re-reads an overlap window) and UNSCORABLE ones never
    # have numbers to compare.
    class Base
      KILOJOULES_PER_KILOCALORIE = 4.184
      MILLISECONDS_PER_MINUTE = 60_000.0

      def initialize(recorder)
        @recorder = recorder
      end

      # Returns true when the record was written, false when it was skipped.
      def call(record)
        return false unless scored?(record)

        record!(record)
        true
      end

      private

      attr_reader :recorder

      def record!(_record)
        raise NotImplementedError, "#{self.class} must implement #record!"
      end

      def scored?(record)
        record["score_state"] == "SCORED" && record["score"].is_a?(Hash)
      end

      def time(value)
        Time.iso8601(value).in_time_zone if value.present?
      end

      def minutes(milliseconds)
        (milliseconds / MILLISECONDS_PER_MINUTE).round if milliseconds
      end

      def kilocalories(kilojoules)
        (kilojoules / KILOJOULES_PER_KILOCALORIE).round(2) if kilojoules
      end
    end
  end
end
