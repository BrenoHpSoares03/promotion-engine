source "https://rubygems.org"

ruby file: ".ruby-version"

gem "importmap-rails", "~> 2.2"
gem "json_schemer", "~> 2.4"
gem "karafka", "~> 2.6"
# Ruby 4 left out the part of CGI that prometheus-client uses to add the processes together.
gem "cgi"
gem "lograge", "~> 0.14"
gem "pg", "~> 1.7"
gem "prometheus-client", "~> 4.2", require: "prometheus/client"
gem "propshaft", "~> 1.3"
gem "puma", "~> 8.0"
gem "rails", "~> 8.1.4"
gem "redis", "~> 5.4"
gem "sidekiq", "~> 8.1"
gem "stimulus-rails", "~> 1.3"
gem "turbo-rails", "~> 2.0"

group :e2e do
  gem "capybara", require: false
  gem "cuprite", require: false
end

group :development, :test do
  gem "brakeman", require: false
  gem "bundler-audit", require: false
  gem "packwerk", require: false
  gem "rspec-rails", "~> 8.1"
  gem "rubocop-rails-omakase", require: false
  gem "simplecov", require: false
end
