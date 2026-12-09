require "test_helper"

class Storage::S3AdapterTest < ActiveSupport::TestCase
  include StorageAdapterContract

  ENDPOINT = "http://minio.test:9000"
  CONFIG = { endpoint: ENDPOINT, bucket: "test-bucket", region: "us-east-1",
             access_key_id: "AKIDEXAMPLE", secret_access_key: "secret" }.freeze

  attr_reader :adapter

  setup do
    @adapter = Storage::S3Adapter.new(**CONFIG)
    signer = Storage::S3::Signer.new(access_key_id: "AKIDEXAMPLE", secret_access_key: "secret", region: "us-east-1")
    @s3 = FakeS3.new(self, endpoint: ENDPOINT, bucket: "test-bucket", signer: signer)
  end

  test "PUTs to a path-style URL keyed by the SHA-256 of the id" do
    adapter.store("photos/cat.png", "meow")
    key = Digest::SHA256.hexdigest("photos/cat.png")
    assert_requested :put, "#{ENDPOINT}/test-bucket/#{key}", body: "meow", times: 1
  end

  test "sends signed SigV4 headers" do
    adapter.store("x", "data")
    req = @s3.requests.last
    assert_match(%r{\AAWS4-HMAC-SHA256 Credential=AKIDEXAMPLE/\d{8}/us-east-1/s3/aws4_request, SignedHeaders=content-type;host;x-amz-content-sha256;x-amz-date, Signature=\h{64}\z},
                 req.headers["Authorization"])
    assert_equal OpenSSL::Digest::SHA256.hexdigest("data"), req.headers["X-Amz-Content-Sha256"]
    assert_equal "minio.test:9000", req.headers["Host"]
  end

  test "a wrong secret is rejected by the server and raised as Storage::Error" do
    bad = Storage::S3Adapter.new(**CONFIG, secret_access_key: "wrong")
    error = assert_raises(Storage::Error) { bad.store("x", "data") }
    assert_match "403 SignatureDoesNotMatch", error.message
  end

  test "GET 404 raises NotFoundError" do
    assert_raises(Storage::NotFoundError) { adapter.retrieve("missing") }
  end

  test "other HTTP errors raise Storage::Error with the S3 error code" do
    stub_request(:get, /minio\.test/).to_return(status: 500, body: "<Error><Code>InternalError</Code></Error>")
    error = assert_raises(Storage::Error) { adapter.retrieve("x") }
    assert_match "500 InternalError", error.message
  end

  test "network failures raise Storage::Error" do
    stub_request(:put, /minio\.test/).to_raise(Errno::ECONNREFUSED)
    assert_raises(Storage::Error) { adapter.store("x", "data") }

    stub_request(:get, /minio\.test/).to_timeout
    assert_raises(Storage::Error) { adapter.retrieve("x") }
  end

  test "uses HTTPS when the endpoint does" do
    stub = stub_request(:put, %r{\Ahttps://s3.us-east-1.amazonaws.com/test-bucket/}).to_return(status: 200)
    Storage::S3Adapter.new(**CONFIG, endpoint: "https://s3.us-east-1.amazonaws.com/").store("x", "data")
    assert_requested stub
  end

  test ".from_env reads S3_* settings and requires credentials" do
    env = { "S3_ENDPOINT" => ENDPOINT, "S3_BUCKET" => "b", "S3_ACCESS_KEY_ID" => "k", "S3_SECRET_ACCESS_KEY" => "s" }
    adapter = Storage::S3Adapter.from_env(env)
    assert_equal [ ENDPOINT, "b" ], [ adapter.endpoint, adapter.bucket ]
    assert_raises(Storage::ConfigurationError) { Storage::S3Adapter.from_env(env.except("S3_SECRET_ACCESS_KEY")) }
  end
end
