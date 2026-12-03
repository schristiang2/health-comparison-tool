require "active_support/core_ext/integer/time"

Rails.application.configure do
  config.enable_reloading = true
  config.eager_load = false
  config.consider_all_requests_local = true
  config.server_timing = true

  if Rails.root.join("tmp/caching-dev.txt").exist?
    config.action_controller.perform_caching = true
    config.cache_store = :memory_store
  else
    config.action_controller.perform_caching = false
    config.cache_store = :null_store
  end

  config.active_storage.service = :local
  config.active_support.deprecation = :log
  config.active_record.migration_error = :page_load
  config.active_record.verbose_query_logs = true
  config.active_job.verbose_enqueue_logs = true
  config.action_view.annotate_rendered_view_with_filenames = true

  # Development-only encryption keys so the app boots without setup.
  # Production must set the ACTIVE_RECORD_ENCRYPTION_* variables.
  config.active_record.encryption.primary_key ||= "dev-primary-key-not-for-production-use"
  config.active_record.encryption.deterministic_key ||= "dev-deterministic-key-not-for-production"
  config.active_record.encryption.key_derivation_salt ||= "dev-key-derivation-salt-not-for-prod"
end
