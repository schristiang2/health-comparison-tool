module AppleHealth
  # Runs one Apple Health import and keeps its ImportRun up to date. Every
  # way in (upload, drop folder, `bin/rails health:import`) goes through here.
  #
  # The export is either the file attached to the run (uploads) or a path on
  # disk (drop folder and CLI, where copying a 2 GB file into Active Storage
  # would only waste space).
  #
  # Failures are recorded on the run rather than raised: retrying a file that
  # is not a valid export would only fail the same way again.
  class ImportJob < ApplicationJob
    PROGRESS_EVENT = "progress.apple_health_import".freeze

    def perform(import_run_id, path: nil, since: nil)
      run = ImportRun.find(import_run_id)
      run.start!

      begin
        result = with_export_path(run, path) do |export_path|
          Importer.new(export_path, since:, on_progress: progress_reporter(run)).call
        end
        run.succeed!(result.to_counts)
      rescue StandardError => error
        run.fail!(error)
        Rails.error.report(error, handled: true, context: { import_run_id: run.id })
      end
    end

    private

    def with_export_path(run, path)
      if path
        yield path.to_s
      elsif run.file.attached?
        run.file.open { |tempfile| yield tempfile.path }
      else
        raise ArgumentError, "Import run #{run.id} has no file attached and no path was given"
      end
    end

    # Saves running counts on the run (so its page shows progress) and
    # publishes them for anyone listening, such as the rake task.
    def progress_reporter(run)
      lambda do |progress|
        run.update_columns(progress.to_counts.merge(updated_at: Time.current))
        ActiveSupport::Notifications.instrument(PROGRESS_EVENT, import_run_id: run.id, **progress.to_h)
      end
    end
  end
end
