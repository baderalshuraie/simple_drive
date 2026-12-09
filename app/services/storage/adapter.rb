module Storage
  # The contract every storage backend implements. Adapters receive and return
  # raw bytes (a binary String); Base64 belongs to the HTTP layer, not here.
  #
  # Each adapter also provides `.from_env`, which builds an instance from
  # environment variables. The constructor itself takes explicit keyword
  # arguments, so tests can build adapters without touching ENV.
  class Adapter
    def self.from_env(env = ENV)
      raise NotImplementedError, "#{name} must implement .from_env"
    end

    # Persist +data+ under +id+. Raises Storage::Error on failure.
    def store(id, data)
      raise NotImplementedError, "#{self.class.name} must implement #store"
    end

    # Return the bytes stored under +id+. Raises Storage::NotFoundError if
    # nothing is stored there, Storage::Error on any other failure.
    def retrieve(id)
      raise NotImplementedError, "#{self.class.name} must implement #retrieve"
    end

    # Helper for .from_env implementations: fetch a required setting.
    def self.require_env(env, key)
      value = env[key]
      raise ConfigurationError, "#{key} must be set" if value.blank?

      value
    end
    private_class_method :require_env
  end
end
