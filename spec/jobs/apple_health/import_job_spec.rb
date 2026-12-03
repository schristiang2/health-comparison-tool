require "rails_helper"

RSpec.describe AppleHealth::ImportJob do
  let(:tmp) { Pathname.new(Dir.mktmpdir) }

  after { FileUtils.rm_rf(tmp) }

  it "imports the file attached to the run and records the counts" do
    run = create(:import_run, :with_export)

    described_class.perform_now(run.id)

    expect(run.reload).to have_attributes(
      status: "succeeded", records_seen: 33, records_imported: 31, records_skipped: 2, error_message: nil
    )
    expect(run.started_at).to be_present
    expect(run.finished_at).to be_present
    expect(MetricSample.from_source("apple_health").count).to eq(12)
  end

  it "imports from a path on disk, with an optional since: date" do
    run = create(:import_run, origin: "cli")
    zip = build_apple_health_zip(tmp.join("export.zip"))

    described_class.perform_now(run.id, path: zip.to_s, since: Date.new(2026, 1, 1))

    expect(run.reload).to have_attributes(status: "succeeded", records_imported: 30, records_skipped: 3)
  end

  it "marks the run failed, without raising, when the file is not an export" do
    run = create(:import_run, filename: "notes.xml")
    run.file.attach(io: StringIO.new("not xml at all"), filename: "notes.xml")

    expect { described_class.perform_now(run.id) }.not_to raise_error
    expect(run.reload).to have_attributes(status: "failed", error_message: /not an Apple Health export/)
    expect(run.finished_at).to be_present
  end

  it "marks the run failed when there is nothing to import" do
    run = create(:import_run)

    described_class.perform_now(run.id)

    expect(run.reload).to have_attributes(status: "failed", error_message: /no file attached/)
  end

  it "saves and publishes running counts while it works" do
    stub_const("AppleHealth::Importer::PROGRESS_INTERVAL", 10)
    run = create(:import_run, :with_export)
    events = []
    subscriber = ActiveSupport::Notifications.subscribe(described_class::PROGRESS_EVENT) { |event| events << event.payload }

    described_class.perform_now(run.id)

    expect(events.map { |payload| payload[:seen] }).to eq([ 10, 20, 30 ])
    expect(events.first).to include(import_run_id: run.id)
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber) if subscriber
  end
end
