module AppleHealth
  # Scheduled in config/schedule.yml. Imports every finished export waiting
  # in the drop folder, one at a time, then files it under processed/ or
  # failed/. See DropFolder for how files are claimed.
  class DropFolderScanJob < ApplicationJob
    def perform
      folder = DropFolder.new(Rails.configuration.x.apple_health_drop_dir)

      folder.ready_files.each do |path|
        claimed = folder.claim(path)
        import(folder, claimed, filename: path.basename.to_s) if claimed
      end
    end

    private

    def import(folder, path, filename:)
      run = ImportRun.create!(source: Importer::SOURCE, origin: "drop_folder", filename:)
      ImportJob.perform_now(run.id, path: path.to_s)
    ensure
      folder.archive(path, succeeded: run&.reload&.succeeded? || false)
    end
  end
end
