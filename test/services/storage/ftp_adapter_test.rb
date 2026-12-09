require "test_helper"

class Storage::FtpAdapterTest < ActiveSupport::TestCase
  include StorageAdapterContract

  # Minimal stand-in for a logged-in Net::FTP session, backed by a Hash.
  class FakeFtp
    attr_reader :files, :commands
    attr_accessor :binary

    def initialize(files)
      @files = files
      @commands = []
    end

    def chdir(dir) = commands << [ :chdir, dir ]
    def close = commands << [ :close ]

    def storbinary(cmd, io, _blocksize)
      name = cmd.delete_prefix("STOR ")
      commands << [ :stor, name ]
      files[name] = io.read.b
    end

    def rename(from, to)
      commands << [ :rename, from, to ]
      files[to] = files.delete(from)
    end

    def retrbinary(cmd, _blocksize)
      name = cmd.delete_prefix("RETR ")
      raise Net::FTPPermError, "550 Failed to open file.\n" unless files.key?(name)

      files[name].each_char.each_slice(7) { |chunk| yield chunk.join } # arrive in pieces, like the real thing
    end
  end

  setup do
    @files = {}
    @sessions = []
    @connector = -> { FakeFtp.new(@files).tap { |ftp| @sessions << ftp } }
  end

  def adapter
    @adapter ||= Storage::FtpAdapter.new(host: "ftp.test", user: "u", password: "p", directory: "/blobs", connector: @connector)
  end

  test "uploads under a temp name, renames to the SHA-256 of the id, in binary mode" do
    adapter.store("../../etc/passwd", "data")
    name = Digest::SHA256.hexdigest("../../etc/passwd")
    ftp = @sessions.last

    assert ftp.binary
    assert_equal [ :chdir, "/blobs" ], ftp.commands.first
    stor = ftp.commands.find { |c| c.first == :stor }
    assert_match(/\A#{name}\.tmp-\h{16}\z/, stor[1])
    assert_includes ftp.commands, [ :rename, stor[1], name ]
    assert_equal({ name => "data" }, @files)
  end

  test "always closes the connection, even on failure" do
    assert_raises(Storage::NotFoundError) { adapter.retrieve("missing") }
    assert_equal [ :close ], @sessions.last.commands.last
  end

  test "connection failures raise Storage::Error" do
    broken = Storage::FtpAdapter.new(host: "x", user: "u", password: "p", connector: -> { raise Errno::ECONNREFUSED })
    assert_raises(Storage::Error) { broken.store("x", "data") }
    assert_raises(Storage::Error) { broken.retrieve("x") }
  end

  test "permission errors other than 550 are Storage::Error, not NotFound" do
    denied = Storage::FtpAdapter.new(host: "x", user: "u", password: "p",
                                     connector: -> { raise Net::FTPPermError, "530 Login incorrect.\n" })
    error = assert_raises(Storage::Error) { denied.retrieve("x") }
    assert_not_kind_of Storage::NotFoundError, error
  end

  test "stays in the login directory when no directory is configured" do
    Storage::FtpAdapter.new(host: "h", user: "u", password: "p", connector: @connector).store("x", "data")
    assert_not @sessions.last.commands.any? { |c| c.first == :chdir }
  end

  test ".from_env reads FTP_* settings" do
    assert_raises(Storage::ConfigurationError) { Storage::FtpAdapter.from_env({}) }
    assert_instance_of Storage::FtpAdapter,
                       Storage::FtpAdapter.from_env("FTP_HOST" => "h", "FTP_USER" => "u", "FTP_PASSWORD" => "p")
  end
end
