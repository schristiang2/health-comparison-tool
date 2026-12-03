source "https://rubygems.org"


gem "rails", "~> 8.0.0"
gem "pg", "~> 1.5"
gem "puma", ">= 6.0"
gem "propshaft"
gem "importmap-rails"
gem "turbo-rails"
gem "stimulus-rails"
gem "bootsnap", require: false
# json 3.x drops options Active Support 8.0 still passes (quirks_mode).
gem "json", "~> 2.10"
gem "tzinfo-data", platforms: %i[windows jruby]

# Background jobs and scheduling
gem "sidekiq", "~> 7.3"
gem "sidekiq-cron", "~> 2.0"

# HTTP clients for the WHOOP and Google Health APIs
gem "faraday", "~> 2.12"
gem "faraday-retry", "~> 2.2"

# Apple Health export parsing (streaming XML, zip archives)
gem "nokogiri", ">= 1.16"
gem "rubyzip", "~> 2.3", require: "zip"

group :development, :test do
  gem "debug", platforms: %i[mri windows], require: "debug/prelude"
  gem "dotenv", "~> 3.1"
  gem "rspec-rails", "~> 7.1"
  gem "factory_bot_rails", "~> 6.4"
  gem "brakeman", require: false
  gem "rubocop-rails-omakase", require: false
end

group :test do
  gem "webmock", "~> 3.24"
end
