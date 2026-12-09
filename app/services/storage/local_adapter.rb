require "digest"
require "fileutils"
require "securerandom"

module Storage
  # Stores each blob as a file under a single root directory.
  #
  # The file name is the SHA-256 of the id, never the id itself. Ids are
  # arbitrary client input ("../../etc/passwd", "a/b/c", names with characters
  # the filesystem dislikes), so hashing guarantees every file lands inside the
  # root and every id maps to a valid, fixed-length name. The first two byte
  # pairs of the hash become subdirectories so no single directory grows huge:
  #
  #   <root>/2c/f2/2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824
  class LocalAdapter < Adapter
    attr_reader :root

    # Only configuration: LOCAL_STORAGE_PATH. Relative paths are resolved
    # against the Rails app root.
    def self.from_env(env = ENV)
      new(root: File.expand_path(require_env(env, "LOCAL_STORAGE_PATH"), Rails.root))
    end

    def initialize(root:)
      @root = File.expand_path(root)
    end

    def store(id, data)
      path = path_for(id)
      FileUtils.mkdir_p(File.dirname(path))
      # Write to a temporary file and rename it into place, so a crash halfway
      # through never leaves a truncated blob behind (rename is atomic).
      tmp = "#{path}.tmp-#{SecureRandom.hex(8)}"
      File.binwrite(tmp, data)
      File.rename(tmp, path)
    rescue SystemCallError => e
      FileUtils.rm_f(tmp) if tmp
      raise Error, "Local storage write failed: #{e.message}"
    end

    def retrieve(id)
      File.binread(path_for(id))
    rescue Errno::ENOENT
      raise NotFoundError, "No local file for blob #{id.inspect}"
    rescue SystemCallError => e
      raise Error, "Local storage read failed: #{e.message}"
    end

    def path_for(id)
      digest = Digest::SHA256.hexdigest(id)
      File.join(root, digest[0, 2], digest[2, 2], digest)
    end
  end
end
