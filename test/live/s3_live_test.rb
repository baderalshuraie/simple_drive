require "test_helper"

# Runs the adapter contract against a real S3-compatible server (MinIO from
# docker-compose.yml, or whatever S3_* points at).
class S3LiveTest < ActiveSupport::TestCase
  include LiveTestHelper
  include StorageAdapterContract

  def adapter
    @adapter ||= Storage::S3Adapter.new(
      endpoint: ENV.fetch("S3_ENDPOINT", "http://localhost:9000"),
      bucket: ENV.fetch("S3_BUCKET", "simple-drive"),
      region: ENV.fetch("S3_REGION", "us-east-1"),
      access_key_id: ENV.fetch("S3_ACCESS_KEY_ID", "minioadmin"),
      secret_access_key: ENV.fetch("S3_SECRET_ACCESS_KEY", "minioadmin")
    )
  end

  test "round-trips a large binary blob" do
    id = unique_id("big.bin")
    bytes = Random.bytes(2 * 1024 * 1024)
    adapter.store(id, bytes)
    assert_equal bytes, adapter.retrieve(id)
  end

  test "ids MinIO would reject as raw keys work because keys are hashed" do
    [ "a/../b", "../x", "a//b", "." ].each do |raw|
      id = unique_id(raw)
      adapter.store(id, "ok")
      assert_equal "ok", adapter.retrieve(id)
    end
  end

  test "wrong credentials are rejected by the real server" do
    bad = Storage::S3Adapter.new(endpoint: adapter.endpoint, bucket: adapter.bucket, region: "us-east-1",
                                 access_key_id: "minioadmin", secret_access_key: "wrong-secret")
    assert_raises(Storage::Error) { bad.store(unique_id("x"), "data") }
  end
end
