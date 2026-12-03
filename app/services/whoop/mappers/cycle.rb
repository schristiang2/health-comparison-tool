module Whoop
  module Mappers
    # GET /v2/cycle: WHOOP's physiological day, from one wake-up to the next.
    # https://developer.whoop.com/docs/developing/user-data/cycle
    #
    # - score.strain becomes `day_strain` over the cycle.
    # - step_count (optional, top level) becomes `steps` over the cycle. The
    #   window is wake-to-wake, not midnight-to-midnight; metadata says so.
    # - score.kilojoule is energy expended over the whole cycle, basal energy
    #   included, so it is NOT `active_energy`. It is kept in metadata (also
    #   converted to kcal) rather than compared against other sources' active
    #   energy.
    #
    # The current cycle has no `end` yet and its strain keeps growing. It is
    # recorded up to "now" and flagged in_progress; later syncs overwrite it in
    # place because the external id stays the same.
    class Cycle < Base
      def initialize(recorder, now: Time.current)
        super(recorder)
        @now = now
      end

      private

      def record!(cycle)
        score = cycle["score"]
        start_at = time(cycle["start"])
        end_at = time(cycle["end"]) || @now
        metadata = {
          cycle_id: cycle["id"],
          window: "wake_to_wake",
          in_progress: cycle["end"].blank?,
          timezone_offset: cycle["timezone_offset"],
          kilojoule: score["kilojoule"],
          total_energy_kcal: kilocalories(score["kilojoule"]),
          average_heart_rate: score["average_heart_rate"],
          max_heart_rate: score["max_heart_rate"]
        }.compact

        sample(cycle, "day_strain", score["strain"], start_at, end_at, metadata)
        sample(cycle, "steps", cycle["step_count"], start_at, end_at, metadata)
      end

      def sample(cycle, metric, value, start_at, end_at, metadata)
        return if value.nil?

        cycle_id = cycle["id"]
        recorder.sample(
          metric: metric, value: value, start_at: start_at, end_at: end_at, metadata: metadata,
          external_id: "cycle-#{cycle_id}/#{metric}"
        )
      end
    end
  end
end
