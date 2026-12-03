namespace :demo do
  desc "Load 120 days of demo data from all three sources (same as db:seed)"
  task load: "db:seed"

  desc "Remove demo data written by db/seeds.rb, leaving real imports alone"
  task clear: :environment do
    counts = [ MetricSample, SleepSession, Workout ].to_h do |model|
      [ model.name, model.where("metadata @> ?", { demo: true }.to_json).delete_all ]
    end
    ImportRun.where("filename LIKE ? OR error_message LIKE ?", "%(demo)", "Demo:%").delete_all
    Connection.where(provider: %w[whoop google_health], external_user_id: "demo-user").delete_all

    puts counts.map { |model, count| "#{model}: #{count} removed" }.join("\n")
  end
end
