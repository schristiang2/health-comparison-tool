module Whoop
  module Mappers
    # GET /v2/recovery records have no start/end of their own: they belong to a
    # cycle (cycle_id) and the sleep that produced them (sleep_id). WHOOP
    # calculates recovery when you wake up, so each metric is a point-in-time
    # sample at the end of that sleep, falling back to the recovery's
    # created_at when the sleep wasn't in this sync's window.
    #
    # Score fields (https://developer.whoop.com/api/#tag/Recovery):
    #   recovery_score (%), resting_heart_rate (bpm), hrv_rmssd_milli (ms),
    #   spo2_percentage (%), skin_temp_celsius (°C, absolute), user_calibrating.
    # SpO2 and skin temperature exist only for WHOOP 4.0+ members.
    #
    # Skin temperature: WHOOP gives an absolute reading, while the shared
    # `skin_temperature_delta` metric is a change from the wearer's baseline.
    # WHOOP's baseline isn't in the API and inventing one here would make the
    # comparison misleading, so the absolute value is kept in metadata only.
    class Recovery < Base
      def initialize(recorder, wake_times: {})
        super(recorder)
        @wake_times = wake_times
      end

      private

      def record!(recovery)
        score = recovery["score"]
        cycle_id = recovery["cycle_id"]
        measured_at = @wake_times[recovery["sleep_id"]] || time(recovery["created_at"])
        metadata = {
          cycle_id: cycle_id,
          sleep_id: recovery["sleep_id"],
          user_calibrating: score["user_calibrating"],
          skin_temp_celsius: score["skin_temp_celsius"]
        }.compact

        {
          "recovery_score" => score["recovery_score"],
          "resting_heart_rate" => score["resting_heart_rate"],
          "hrv_rmssd" => score["hrv_rmssd_milli"], # already milliseconds
          "oxygen_saturation" => score["spo2_percentage"]
        }.each do |metric, value|
          next if value.nil?

          recorder.sample(
            metric: metric, value: value, start_at: measured_at, metadata: metadata,
            # One recovery becomes several samples, so the id is per metric.
            external_id: "recovery-#{cycle_id}/#{metric}"
          )
        end
      end
    end
  end
end
