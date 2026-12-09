source "https://rubygems.org"

# Only the Rails frameworks this API loads (see config/application.rb),
# instead of the "rails" meta-gem, which would also pull in Active Storage,
# Action Mailer, Action Cable, etc. None of those are used.
RAILS_VERSION = [ "~> 8.1.4", ">= 8.1.4.1" ].freeze
gem "railties", *RAILS_VERSION
gem "activesupport", *RAILS_VERSION
gem "activemodel", *RAILS_VERSION
gem "activejob", *RAILS_VERSION
gem "activerecord", *RAILS_VERSION
gem "actionpack", *RAILS_VERSION
gem "actionview", *RAILS_VERSION
# Use sqlite3 as the database for Active Record
gem "sqlite3", ">= 2.1"
# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"
# Build JSON APIs with ease [https://github.com/rails/jbuilder]
# gem "jbuilder"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
# gem "bcrypt", "~> 3.1.7"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[ windows jruby ]

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

# FTP client for the FTP storage backend
gem "net-ftp"

# Use Rack CORS for handling Cross-Origin Resource Sharing (CORS), making cross-origin Ajax possible
# gem "rack-cors"

group :development, :test do
  # Load settings from .env (see .env.example)
  gem "dotenv"

  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"

  # Audits gems for known security defects (use config/bundler-audit.yml to ignore issues)
  gem "bundler-audit", require: false

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem "brakeman", require: false

  # Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
  gem "rubocop-rails-omakase", require: false
end

group :test do
  # Stub HTTP requests in the S3 adapter's unit tests
  gem "webmock"
end
