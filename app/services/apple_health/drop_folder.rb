require "fileutils"
require "securerandom"

module AppleHealth
  # The folder exports can be dropped into (AirDrop, iCloud Drive sync, scp)
  # to be imported on the next scan. Layout:
  #
  #   <root>/export.zip              waiting
  #   <root>/processing/<stamped>    claimed by a scan, being imported
  #   <root>/processed/<stamped>     imported
  #   <root>/failed/<stamped>        import failed; see the ImportRun's error
  #
  # A file is only picked up once it has stopped changing for SETTLE_TIME.
  # Both mtime and ctime are checked: a copy can keep the original mtime, but
  # every write still bumps ctime.
  #
  # Claiming is a rename into processing/, which is atomic on one file
  # system, so two overlapping scans can never import the same file.
  class DropFolder
    EXTENSIONS = %w[.xml .zip].freeze
    SETTLE_TIME = 60 # seconds
    PROCESSING = "processing".freeze
    PROCESSED = "processed".freeze
    FAILED = "failed".freeze

    attr_reader :root

    def initialize(root, settle_time: SETTLE_TIME)
      @root = Pathname.new(root)
      @settle_time = settle_time
    end

    # Exports in the root that are finished being written, oldest first.
    def ready_files
      return [] unless root.directory?

      root.children.select { |path| export_file?(path) && settled?(path) }.sort_by(&:mtime)
    end

    # Moves the file into processing/ under a unique, timestamped name.
    # Returns the new path, or nil if another scan claimed it first.
    def claim(path)
      target = subfolder(PROCESSING).join("#{timestamp}-#{SecureRandom.hex(3)}-#{path.basename}")
      File.rename(path, target)
      target
    rescue Errno::ENOENT
      nil
    end

    # Moves a claimed file to processed/ or failed/. Returns the new path.
    def archive(path, succeeded:)
      target = subfolder(succeeded ? PROCESSED : FAILED).join(path.basename)
      FileUtils.mv(path, target)
      target
    end

    private

    def export_file?(path)
      path.file? && !path.basename.to_s.start_with?(".") && EXTENSIONS.include?(path.extname.downcase)
    end

    def settled?(path)
      stat = path.stat
      [ stat.mtime, stat.ctime ].max <= Time.now - @settle_time
    end

    def subfolder(name)
      root.join(name).tap { |dir| FileUtils.mkdir_p(dir) }
    end

    def timestamp = Time.now.strftime("%Y%m%d-%H%M%S")
  end
end
