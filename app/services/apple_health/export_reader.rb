require "nokogiri"
require "zip"

module AppleHealth
  # Streams the <Record> and <Workout> elements out of an Apple Health export
  # as ExportRecord and ExportWorkout value objects.
  #
  # Real exports are 0.5-2+ GB, so the document is never loaded: it is read
  # node by node with Nokogiri::XML::Reader. Accepts either export.xml or the
  # export.zip the Health app shares; for a zip, export.xml is inflated as it
  # is read, straight out of the archive, without unpacking it to disk.
  #
  #   AppleHealth::ExportReader.new("export.zip").each do |entry|
  #     entry # => AppleHealth::ExportRecord or AppleHealth::ExportWorkout
  #   end
  class ExportReader
    include Enumerable

    class UnsupportedFile < StandardError; end

    ZIP_SIGNATURE = "PK\x03\x04".b.freeze
    UTF8_BOM = "\xEF\xBB\xBF".b.freeze
    EXPORT_FILENAME = "export.xml".freeze

    # RECOVER: some iOS versions wrote a slightly malformed DTD at the top of
    # the file. NONET: never fetch anything. HUGE: lift libxml2's size limits.
    PARSE_OPTIONS = Nokogiri::XML::ParseOptions::RECOVER |
                    Nokogiri::XML::ParseOptions::NONET |
                    Nokogiri::XML::ParseOptions::HUGE

    ELEMENT = Nokogiri::XML::Reader::TYPE_ELEMENT
    END_ELEMENT = Nokogiri::XML::Reader::TYPE_END_ELEMENT

    # Sniffs the first bytes of a path or IO: :zip, :xml, or nil.
    def self.format_of(path_or_io)
      head = read_head(path_or_io).to_s.b
      if head.start_with?(ZIP_SIGNATURE)
        :zip
      elsif head.delete_prefix(UTF8_BOM).lstrip.start_with?("<")
        :xml
      end
    end

    def self.read_head(path_or_io, length = 64)
      return File.open(path_or_io, "rb") { |file| file.read(length) } unless path_or_io.respond_to?(:read)

      path_or_io.rewind if path_or_io.respond_to?(:rewind)
      path_or_io.read(length).tap { path_or_io.rewind if path_or_io.respond_to?(:rewind) }
    end
    private_class_method :read_head

    # Apple writes "2026-11-01 07:12:03 -0500". Time.new parses that format
    # directly and is much faster than Time.strptime over millions of rows.
    def self.parse_time(value)
      Time.new(value) if value
    rescue ArgumentError
      nil
    end

    def initialize(path)
      @path = path.to_s
    end

    def each(&block)
      return enum_for(:each) unless block

      open_export_xml { |io| parse(io, &block) }
    end

    private

    def open_export_xml(&block)
      case self.class.format_of(@path)
      when :xml then File.open(@path, "rb", &block)
      when :zip then open_zipped_export_xml(&block)
      else raise UnsupportedFile, "This file is not an Apple Health export.xml or export.zip"
      end
    end

    def open_zipped_export_xml(&block)
      Zip::File.open(@path) do |zip|
        entry = zip.entries.find { |e| export_xml_entry?(e) }
        raise UnsupportedFile, "The zip file does not contain an export.xml" unless entry

        entry.get_input_stream(&block)
      end
    end

    # The Health app zips "apple_health_export/export.xml" next to
    # export_cda.xml and workout routes. Skip macOS resource-fork copies.
    def export_xml_entry?(entry)
      entry.file? && File.basename(entry.name) == EXPORT_FILENAME && !entry.name.start_with?("__MACOSX/")
    end

    def parse(io)
      reader = Nokogiri::XML::Reader.from_io(io, nil, nil, PARSE_OPTIONS)
      workout = nil # [attributes, statistics] while inside a <Workout>

      reader.each do |node|
        case node.node_type
        when ELEMENT
          case node.name
          when "Record"
            yield build_record(node.attribute_hash)
          when "Workout"
            workout = [ node.attribute_hash, [] ]
            if node.empty_element?
              yield build_workout(*workout)
              workout = nil
            end
          when "WorkoutStatistics"
            workout&.last&.push(build_statistic(node.attribute_hash))
          end
        when END_ELEMENT
          if node.name == "Workout" && workout
            yield build_workout(*workout)
            workout = nil
          end
        end
      end
    end

    def build_record(attributes)
      ExportRecord.new(
        type: attributes["type"],
        value: attributes["value"],
        unit: attributes["unit"],
        source_name: attributes["sourceName"],
        start_at: self.class.parse_time(attributes["startDate"]),
        end_at: self.class.parse_time(attributes["endDate"])
      )
    end

    def build_workout(attributes, statistics)
      ExportWorkout.new(
        activity_type: attributes["workoutActivityType"],
        source_name: attributes["sourceName"],
        start_at: self.class.parse_time(attributes["startDate"]),
        end_at: self.class.parse_time(attributes["endDate"]),
        duration: quantity(attributes["duration"], attributes["durationUnit"]),
        total_energy: quantity(attributes["totalEnergyBurned"], attributes["totalEnergyBurnedUnit"]),
        total_distance: quantity(attributes["totalDistance"], attributes["totalDistanceUnit"]),
        statistics:
      )
    end

    def build_statistic(attributes)
      ExportWorkout::Statistic.new(
        type: attributes["type"],
        unit: attributes["unit"],
        sum: number(attributes["sum"]),
        average: number(attributes["average"]),
        minimum: number(attributes["minimum"]),
        maximum: number(attributes["maximum"])
      )
    end

    def quantity(value, unit)
      number = number(value)
      ExportWorkout::Quantity.new(number, unit) if number
    end

    def number(value) = value && Float(value, exception: false)
  end
end
