namespace :health do
  desc 'Import an Apple Health export: bin/rails "health:import[path/to/export.zip]" (optional SINCE=2026-01-01)'
  task :import, [ :path ] => :environment do |_task, args|
    abort 'Usage: bin/rails "health:import[path/to/export.zip]" [SINCE=YYYY-MM-DD]' if args[:path].blank?

    path = File.expand_path(args[:path])
    abort "No such file: #{path}" unless File.file?(path)

    since = begin
      ENV["SINCE"].presence && Date.iso8601(ENV["SINCE"])
    rescue Date::Error
      abort "SINCE must be a date like 2026-01-01, got #{ENV["SINCE"].inspect}"
    end

    run = ImportRun.create!(source: AppleHealth::Importer::SOURCE, origin: "cli", filename: File.basename(path))
    puts "Importing #{path}#{" (since #{since})" if since} as import run ##{run.id}..."

    progress = ActiveSupport::Notifications.subscribe(AppleHealth::ImportJob::PROGRESS_EVENT) do |event|
      counts = event.payload
      puts format("  %<seen>12s records read, %<imported>12s imported, %<skipped>12s skipped",
                  seen: counts[:seen].to_fs(:delimited),
                  imported: counts[:imported].to_fs(:delimited),
                  skipped: counts[:skipped].to_fs(:delimited))
    end

    begin
      AppleHealth::ImportJob.perform_now(run.id, path:, since:)
    ensure
      ActiveSupport::Notifications.unsubscribe(progress)
    end

    run.reload
    if run.succeeded?
      puts "Done in #{run.duration.round(1)}s: #{run.records_seen.to_fs(:delimited)} records read, " \
           "#{run.records_imported.to_fs(:delimited)} imported, #{run.records_skipped.to_fs(:delimited)} skipped."
    else
      abort "Import failed: #{run.error_message}"
    end
  end
end
