# Generic OAuth connection. Defaults to WHOOP; use the provider traits for
# other sources, e.g. create(:connection, :google_health, :expired).
FactoryBot.define do
  factory :connection do
    provider { "whoop" }
    sequence(:external_user_id) { |n| (10_000 + n).to_s }
    sequence(:access_token) { |n| "access-token-#{n}" }
    sequence(:refresh_token) { |n| "refresh-token-#{n}" }
    expires_at { 1.hour.from_now }
    scopes { "offline" }
    status { "connected" }

    trait :whoop do
      provider { "whoop" }
    end

    trait :google_health do
      provider { "google_health" }
    end

    trait :expired do
      expires_at { 5.minutes.ago }
    end

    trait :synced do
      last_synced_at { 1.hour.ago }
    end

    trait :needs_reauth do
      status { "needs_reauth" }
      last_error { "Access was revoked" }
    end
  end
end
