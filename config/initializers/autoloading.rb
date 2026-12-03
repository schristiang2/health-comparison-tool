# Teach Zeitwerk that files named oauth.rb define an `OAuth` constant
# (e.g. app/services/whoop/oauth.rb => Whoop::OAuth). Scoped to the
# autoloaders so it doesn't change String#camelize elsewhere.
Rails.autoloaders.each do |autoloader|
  autoloader.inflector.inflect("oauth" => "OAuth")
end
