require "zip"

# Helpers for building Apple Health export files in specs.
module AppleHealthExports
  def apple_health_fixture_path
    Rails.root.join("spec/fixtures/files/apple_health/export.xml")
  end

  # Zips an export.xml the way the Health app does, as
  # apple_health_export/export.xml next to export_cda.xml.
  def build_apple_health_zip(path, xml: apple_health_fixture_path.read, entry: "apple_health_export/export.xml")
    Zip::File.open(path.to_s, Zip::File::CREATE) do |zip|
      zip.get_output_stream(entry) { |io| io.write(xml) }
      zip.get_output_stream("apple_health_export/export_cda.xml") { |io| io.write("<ClinicalDocument/>") }
    end
    Pathname.new(path)
  end

  # A minimal export.xml wrapped around the given <Record>/<Workout> elements.
  def apple_health_xml(elements)
    <<~XML
      <?xml version="1.0" encoding="UTF-8"?>
      <HealthData locale="en_US">
      #{elements}
      </HealthData>
    XML
  end

  def write_apple_health_xml(path, elements)
    File.write(path, apple_health_xml(elements))
    Pathname.new(path)
  end
end

RSpec.configure do |config|
  config.include AppleHealthExports
end
