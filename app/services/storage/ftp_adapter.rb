require "digest"
require "net/ftp"
require "securerandom"
require "stringio"

module Storage
  # Stores blobs as files on an FTP server, using the net-ftp gem.
  #
  # As with the local adapter, the remote file name is the SHA-256 of the id,
  # so ids can never name a path outside the configured directory. Uploads go
  # to a temporary name and are renamed into place, so a dropped connection
  # never leaves a half-written blob under the real name.
  class FtpAdapter < Adapter
    CONNECTION_ERRORS = [ Net::FTPError, SocketError, SystemCallError, IOError, Timeout::Error, OpenSSL::SSL::SSLError ].freeze

    def self.from_env(env = ENV)
      new(
        host: require_env(env, "FTP_HOST"),
        port: (env["FTP_PORT"].presence || 21).to_i,
        user: require_env(env, "FTP_USER"),
        password: require_env(env, "FTP_PASSWORD"),
        directory: env["FTP_DIRECTORY"].presence # nil = the user's login directory
      )
    end

    # connector: how to open a logged-in session. Defaults to a real Net::FTP
    # connection; tests pass a fake.
    def initialize(host:, user:, password:, port: 21, directory: nil, timeout: 10, connector: nil)
      @directory = directory
      @connector = connector || lambda {
        Net::FTP.new(host, port: port, username: user, password: password, passive: true,
                           open_timeout: timeout, read_timeout: timeout)
      }
    end

    def store(id, data)
      name = remote_name(id)
      tmp = "#{name}.tmp-#{SecureRandom.hex(8)}"
      session do |ftp|
        ftp.storbinary("STOR #{tmp}", StringIO.new(data), Net::FTP::DEFAULT_BLOCKSIZE)
        ftp.rename(tmp, name)
      end
    rescue *CONNECTION_ERRORS => e
      raise Error, "FTP upload failed: #{e.class}: #{e.message.strip}"
    end

    def retrieve(id)
      data = +""
      session do |ftp|
        ftp.retrbinary("RETR #{remote_name(id)}", Net::FTP::DEFAULT_BLOCKSIZE) { |chunk| data << chunk }
      end
      data.b
    rescue Net::FTPPermError => e
      # 550 = "Requested action not taken. File unavailable."
      raise NotFoundError, "FTP file for blob #{id.inspect} not found" if e.message.start_with?("550")

      raise Error, "FTP download failed: #{e.message.strip}"
    rescue *CONNECTION_ERRORS => e
      raise Error, "FTP download failed: #{e.class}: #{e.message.strip}"
    end

    def remote_name(id)
      Digest::SHA256.hexdigest(id)
    end

    private

    # One short-lived connection per operation: simple, and nothing to go stale.
    def session
      ftp = @connector.call
      ftp.binary = true
      ftp.chdir(@directory) if @directory
      yield ftp
    ensure
      ftp&.close
    end
  end
end
