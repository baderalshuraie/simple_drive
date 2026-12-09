require "test_helper"

# Runs the adapter contract against a real FTP server (the one in
# docker-compose.yml, or whatever FTP_* points at).
class FtpLiveTest < ActiveSupport::TestCase
  include LiveTestHelper
  include StorageAdapterContract

  def adapter
    @adapter ||= Storage::FtpAdapter.new(
      host: ENV.fetch("FTP_HOST", "localhost"),
      port: ENV.fetch("FTP_PORT", "21").to_i,
      user: ENV.fetch("FTP_USER", "ftpuser"),
      password: ENV.fetch("FTP_PASSWORD", "ftppass"),
      directory: ENV["FTP_DIRECTORY"].presence
    )
  end

  test "round-trips a large binary blob" do
    id = unique_id("big.bin")
    bytes = Random.bytes(1024 * 1024)
    adapter.store(id, bytes)
    assert_equal bytes, adapter.retrieve(id)
  end

  test "wrong password raises Storage::Error" do
    bad = Storage::FtpAdapter.new(host: ENV.fetch("FTP_HOST", "localhost"), port: ENV.fetch("FTP_PORT", "21").to_i,
                                  user: ENV.fetch("FTP_USER", "ftpuser"), password: "wrong")
    assert_raises(Storage::Error) { bad.store(unique_id("x"), "data") }
  end
end
