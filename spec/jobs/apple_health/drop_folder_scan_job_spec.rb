require "rails_helper"

RSpec.describe AppleHealth::DropFolderScanJob do
  include ActiveSupport::Testing::TimeHelpers

  let(:drop_dir) { Pathname.new(Dir.mktmpdir) }

  around do |example|
    original = Rails.configuration.x.apple_health_drop_dir
    Rails.configuration.x.apple_health_drop_dir = drop_dir
    example.run
  ensure
    Rails.configuration.x.apple_health_drop_dir = original
    FileUtils.rm_rf(drop_dir)
  end

  def files_in(subfolder)
    dir = drop_dir.join(subfolder)
    dir.exist? ? dir.children.map { |path| path.basename.to_s } : []
  end

  it "imports finished exports and files them under processed/ or failed/" do
    build_apple_health_zip(drop_dir.join("export.zip"))
    drop_dir.join("broken.xml").write("this is not an export")

    travel(2.minutes) { described_class.perform_now }

    expect(files_in("processed")).to contain_exactly(match(/\A\d{8}-\d{6}-\h{6}-export\.zip\z/))
    expect(files_in("failed")).to contain_exactly(match(/-broken\.xml\z/))
    expect(files_in("processing")).to be_empty
    expect(drop_dir.children.select(&:file?)).to be_empty

    runs = ImportRun.where(origin: "drop_folder")
    expect(runs.find_by!(filename: "export.zip")).to have_attributes(source: "apple_health", status: "succeeded", records_seen: 33)
    expect(runs.find_by!(filename: "broken.xml")).to have_attributes(status: "failed")
    expect(Workout.from_source("apple_health").count).to eq(3)
  end

  it "leaves files that may still be copying for the next scan" do
    build_apple_health_zip(drop_dir.join("export.zip"))

    described_class.perform_now

    expect(drop_dir.join("export.zip")).to exist
    expect(ImportRun.count).to eq(0)
  end

  it "does nothing when the drop folder does not exist yet" do
    FileUtils.rm_rf(drop_dir)

    expect { described_class.perform_now }.not_to change(ImportRun, :count)
  end
end
