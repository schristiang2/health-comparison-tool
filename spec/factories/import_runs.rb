FactoryBot.define do
  factory :import_run do
    source { "apple_health" }
    origin { "upload" }
    filename { "export.xml" }

    # Attaches the hand-written fixture export (spec/fixtures/files/apple_health/export.xml).
    trait :with_export do
      after(:build) do |run|
        run.file.attach(
          io: StringIO.new(Rails.root.join("spec/fixtures/files/apple_health/export.xml").binread),
          filename: run.filename,
          content_type: "application/xml"
        )
      end
    end

    trait :running do
      status { "running" }
      started_at { 1.minute.ago }
    end

    trait :succeeded do
      status { "succeeded" }
      started_at { 2.minutes.ago }
      finished_at { 1.minute.ago }
      records_seen { 33 }
      records_imported { 31 }
      records_skipped { 2 }
    end

    trait :failed do
      status { "failed" }
      started_at { 2.minutes.ago }
      finished_at { 1.minute.ago }
      error_message { "This file is not an Apple Health export.xml or export.zip" }
    end
  end
end
