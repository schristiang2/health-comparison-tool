require "sidekiq/web"
require "sidekiq/cron/web"

redis_config = { url: ENV.fetch("REDIS_URL", "redis://localhost:6379/0") }

Sidekiq.configure_server do |config|
  config.redis = redis_config

  schedule_file = Rails.root.join("config/schedule.yml")
  if schedule_file.exist?
    Sidekiq::Cron::Job.load_from_hash!(YAML.load_file(schedule_file) || {})
  end
end

Sidekiq.configure_client do |config|
  config.redis = redis_config
end

# The whole app, including /sidekiq, sits behind the same basic auth.
Sidekiq::Web.use Rack::Auth::Basic do |username, password|
  ActiveSupport::SecurityUtils.secure_compare(username, ENV.fetch("APP_USERNAME", "admin")) &
    ActiveSupport::SecurityUtils.secure_compare(password, ENV.fetch("APP_PASSWORD", ""))
end
