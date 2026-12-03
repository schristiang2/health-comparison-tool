module GoogleHealth
  # Base class for every failure the Google Health integration raises on
  # purpose. Callers rescue this to report a problem without crashing.
  class Error < StandardError; end
end
