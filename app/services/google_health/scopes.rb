module GoogleHealth
  # The read-only scopes Health Comparison Tool asks for. Every Google Health scope is
  # "Restricted": a published app needs Google's security review, while a
  # personal app can run in testing mode with the developer's own account
  # (refresh tokens then expire after 7 days).
  #
  # Scope per data type: https://developers.google.com/health/data-types
  # Scope URLs: https://developers.google.com/health/reference/rest/v4/users/getIdentity
  module Scopes
    PREFIX = "https://www.googleapis.com/auth/googlehealth.".freeze

    # steps, active energy, VO2 max, exercise
    ACTIVITY_AND_FITNESS = "#{PREFIX}activity_and_fitness.readonly".freeze
    # heart rate, resting heart rate, HRV, SpO2, respiratory rate
    HEALTH_METRICS = "#{PREFIX}health_metrics_and_measurements.readonly".freeze
    # sleep sessions and stages
    SLEEP = "#{PREFIX}sleep.readonly".freeze

    REQUESTED = [ ACTIVITY_AND_FITNESS, HEALTH_METRICS, SLEEP ].freeze

    DESCRIPTIONS = {
      ACTIVITY_AND_FITNESS => "activity (steps, active energy, VO2 max, workouts)",
      HEALTH_METRICS => "health metrics (heart rate, HRV, blood oxygen, respiratory rate)",
      SLEEP => "sleep"
    }.freeze

    module_function

    def parse(scope_string) = scope_string.to_s.split

    # Google returns the scopes the user actually granted in the token
    # response's space-delimited `scope` field. With granular consent the user
    # can untick some of them.
    def granted(scope_string) = parse(scope_string) & REQUESTED

    def missing(scope_string) = REQUESTED - parse(scope_string)

    def describe(scopes) = scopes.map { |scope| DESCRIPTIONS.fetch(scope, scope) }.to_sentence
  end
end
