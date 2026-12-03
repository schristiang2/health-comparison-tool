require_relative "boot"

require "rails"
require "active_model/railtie"
require "active_job/railtie"
require "active_record/railtie"
require "active_storage/engine"
require "action_controller/railtie"
require "action_view/railtie"
# RSpec is used instead of Minitest, so rails/test_unit is not loaded.

Bundler.require(*Rails.groups)

if %w[development test].include?(Rails.env) && defined?(Dotenv)
  Dotenv.load(".env.#{Rails.env}.local", ".env.local", ".env")
end

module HealthCompare
  class Application < Rails::Application
    config.load_defaults 8.0

    config.autoload_lib(ignore: %w[assets tasks])

    config.time_zone = ENV.fetch("APP_TIME_ZONE", "Eastern Time (US & Canada)")

    config.active_job.queue_adapter = :sidekiq

    config.generators do |g|
      g.test_framework :rspec
      g.factory_bot dir: "spec/factories"
    end

    # OAuth tokens are encrypted at rest. Keys come from the environment
    # (generate them with `bin/rails db:encryption:init`).
    config.active_record.encryption.primary_key = ENV["ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY"]
    config.active_record.encryption.deterministic_key = ENV["ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY"]
    config.active_record.encryption.key_derivation_salt = ENV["ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT"]

    # Where the drop-folder importer looks for Apple Health exports.
    config.x.apple_health_drop_dir = Pathname.new(
      ENV["APPLE_HEALTH_DROP_DIR"].presence || Rails.root.join("storage/imports/apple_health")
    )

    config.x.app_base_url = ENV.fetch("APP_BASE_URL", "http://localhost:3000")
  end
end
