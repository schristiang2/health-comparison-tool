module ConnectionsHelper
  STATUS_LABELS = {
    "connected" => "Connected",
    "needs_reauth" => "Needs reconnecting",
    "error" => "Error",
    "not_connected" => "Not connected"
  }.freeze

  # Provided by the Apple Health importer feature.
  APPLE_HEALTH_IMPORT_COMMAND = 'bin/rails "apple_health:import[path/to/export.zip]"'.freeze

  # Routes owned by the WHOOP and Google Health features, per provider.
  def connection_paths(provider)
    case provider.to_s
    when "whoop"
      { connect: whoop_connect_path, sync: whoop_sync_path, disconnect: whoop_disconnect_path }
    when "google_health"
      { connect: google_health_connect_path, sync: google_health_sync_path, disconnect: google_health_disconnect_path }
    else
      raise ArgumentError, "no connection routes for #{provider.inspect}"
    end
  end

  def connection_status_badge(connection)
    status = connection&.status || "not_connected"
    tag.span(STATUS_LABELS.fetch(status, status.humanize), class: "badge badge-#{status.dasherize}")
  end

  def import_run_status_badge(run)
    tag.span(run.status.humanize, class: "badge badge-#{run.status}")
  end

  def import_run_counts(run)
    "#{number_with_delimiter(run.records_imported)} imported · #{number_with_delimiter(run.records_skipped)} skipped"
  end

  def apple_health_import_command = APPLE_HEALTH_IMPORT_COMMAND
end
