require "rails_helper"

RSpec.describe AppleHealth::DropFolder do
  include ActiveSupport::Testing::TimeHelpers

  subject(:folder) { described_class.new(root) }

  let(:root) { Pathname.new(Dir.mktmpdir) }

  after { FileUtils.rm_rf(root) }

  def drop(name, content = "<HealthData/>")
    root.join(name).tap { |path| path.write(content) }
  end

  describe "#ready_files" do
    it "ignores files that changed within the last minute (they may still be copying)" do
      drop("export.zip")

      expect(folder.ready_files).to be_empty
      travel(2.minutes) { expect(folder.ready_files.map(&:basename).map(&:to_s)).to eq([ "export.zip" ]) }
    end

    it "only picks up .xml and .zip files, skipping hidden files and folders" do
      drop("export.XML")
      drop("notes.txt")
      drop(".export.zip")
      root.join("processed").mkpath

      travel(2.minutes) { expect(folder.ready_files.map(&:basename).map(&:to_s)).to eq([ "export.XML" ]) }
    end

    it "returns nothing when the folder does not exist" do
      expect(described_class.new(root.join("missing")).ready_files).to eq([])
    end
  end

  describe "#claim" do
    it "moves the file into processing/ under a unique timestamped name" do
      claimed = folder.claim(drop("export.zip"))

      expect(claimed.dirname).to eq(root.join("processing"))
      expect(claimed.basename.to_s).to match(/\A\d{8}-\d{6}-\h{6}-export\.zip\z/)
      expect(claimed).to exist
      expect(root.join("export.zip")).not_to exist
    end

    it "returns nil when another scan already claimed the file" do
      path = drop("export.zip")
      folder.claim(path)

      expect(described_class.new(root).claim(path)).to be_nil
    end
  end

  describe "#archive" do
    it "files imported exports under processed/ and failed ones under failed/" do
      good = folder.claim(drop("good.xml"))
      bad = folder.claim(drop("bad.xml"))

      expect(folder.archive(good, succeeded: true)).to eq(root.join("processed", good.basename))
      expect(folder.archive(bad, succeeded: false)).to eq(root.join("failed", bad.basename))
      expect(root.join("processing").children).to be_empty
    end
  end
end
