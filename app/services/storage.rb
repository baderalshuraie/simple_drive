# The storage layer: one interface (Storage::Adapter) with interchangeable
# backends. Callers ask this module for an adapter and never need to know which
# concrete class they got.
#
#   Storage.adapter              # backend chosen by ENV["STORAGE_BACKEND"]
#   Storage.adapter("database")  # a specific backend, by name
module Storage
  class Error < StandardError; end
  class NotFoundError < Error; end
  class ConfigurationError < Error; end

  # Backend name (as used in STORAGE_BACKEND and the blobs.backend column)
  # => adapter class name. Adding a backend means adding one line here.
  ADAPTERS = {
    "s3" => "Storage::S3Adapter",
    "database" => "Storage::DatabaseAdapter",
    "local" => "Storage::LocalAdapter",
    "ftp" => "Storage::FtpAdapter"
  }.freeze

  def self.backend_name
    ENV.fetch("STORAGE_BACKEND", "local")
  end

  def self.adapter(name = backend_name)
    class_name = ADAPTERS.fetch(name) do
      raise ConfigurationError,
            "Unknown storage backend #{name.inspect} (expected one of: #{ADAPTERS.keys.join(', ')})"
    end
    class_name.constantize.from_env
  end
end
