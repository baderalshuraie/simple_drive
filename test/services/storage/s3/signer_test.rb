require "test_helper"

# Checks the hand-written SigV4 signer against the worked examples AWS
# publishes, so the expected values below come from AWS, not from our code:
# https://docs.aws.amazon.com/AmazonS3/latest/API/sig-v4-header-based-auth.html
# (section "Examples: Signature Calculations"), and the signing-key example in
# https://docs.aws.amazon.com/IAM/latest/UserGuide/create-signed-request.html
class Storage::S3::SignerTest < ActiveSupport::TestCase
  # AWS's documented example credentials (not real keys).
  ACCESS_KEY = "AKIAIOSFODNN7EXAMPLE"
  SECRET_KEY = "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY"
  TIME = Time.utc(2013, 5, 24)
  EMPTY_SHA = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"

  def signer
    Storage::S3::Signer.new(access_key_id: ACCESS_KEY, secret_access_key: SECRET_KEY, region: "us-east-1")
  end

  def sign(method, url, headers: {}, payload_hash: EMPTY_SHA)
    signer.sign(method: method, uri: URI(url), headers: headers, payload_hash: payload_hash, time: TIME)
  end

  def signature_of(headers)
    headers["Authorization"][/Signature=(\h{64})\z/, 1]
  end

  # --- Example: GET Object --------------------------------------------------

  test "AWS example GET Object: canonical request" do
    headers = sign("GET", "https://examplebucket.s3.amazonaws.com/test.txt", headers: { "Range" => "bytes=0-9" })
    expected = <<~CANONICAL.chomp
      GET
      /test.txt

      host:examplebucket.s3.amazonaws.com
      range:bytes=0-9
      x-amz-content-sha256:e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855
      x-amz-date:20130524T000000Z

      host;range;x-amz-content-sha256;x-amz-date
      e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855
    CANONICAL
    actual = signer.canonical_request(method: "GET", uri: URI("https://examplebucket.s3.amazonaws.com/test.txt"),
                                      headers: headers.except("Authorization"), payload_hash: EMPTY_SHA)
    assert_equal expected, actual
  end

  test "AWS example GET Object: string to sign" do
    canonical = signer.canonical_request(
      method: "GET", uri: URI("https://examplebucket.s3.amazonaws.com/test.txt"), payload_hash: EMPTY_SHA,
      headers: { "Host" => "examplebucket.s3.amazonaws.com", "Range" => "bytes=0-9",
                 "x-amz-content-sha256" => EMPTY_SHA, "x-amz-date" => "20130524T000000Z" }
    )
    expected = <<~STS.chomp
      AWS4-HMAC-SHA256
      20130524T000000Z
      20130524/us-east-1/s3/aws4_request
      7344ae5b7ee6c3e7e6b0fe0640412a37625d1fbfff95c48bbb2dc43964946972
    STS
    assert_equal expected, signer.string_to_sign(time: TIME, canonical_request: canonical)
  end

  test "AWS example GET Object: signature and Authorization header" do
    headers = sign("GET", "https://examplebucket.s3.amazonaws.com/test.txt", headers: { "Range" => "bytes=0-9" })
    assert_equal "f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41", signature_of(headers)
    assert_equal "AWS4-HMAC-SHA256 Credential=AKIAIOSFODNN7EXAMPLE/20130524/us-east-1/s3/aws4_request, " \
                 "SignedHeaders=host;range;x-amz-content-sha256;x-amz-date, " \
                 "Signature=f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41",
                 headers["Authorization"]
    assert_equal "20130524T000000Z", headers["X-Amz-Date"]
    assert_equal EMPTY_SHA, headers["X-Amz-Content-Sha256"]
  end

  # --- Example: PUT Object --------------------------------------------------

  test "AWS example PUT Object (key needs encoding, extra signed headers)" do
    payload_hash = OpenSSL::Digest::SHA256.hexdigest("Welcome to Amazon S3.")
    assert_equal "44ce7dd67c959e0d3524ffac1771dfbba87d2b6b4b4e99e42034a8b803f8b072", payload_hash

    url = "https://examplebucket.s3.amazonaws.com/#{Storage::S3::Signer.encode_path('test$file.text')}"
    headers = sign("PUT", url, payload_hash: payload_hash, headers: {
      "Date" => "Fri, 24 May 2013 00:00:00 GMT",
      "x-amz-storage-class" => "REDUCED_REDUNDANCY"
    })

    assert_equal "98ad721746da40c64f1a55b78f14c238d841ea1380cd77a1b5971af0ece108bd", signature_of(headers)
    assert_includes headers["Authorization"], "SignedHeaders=date;host;x-amz-content-sha256;x-amz-date;x-amz-storage-class,"
  end

  # --- Examples with query strings ------------------------------------------

  test "AWS example GET Bucket Lifecycle (valueless query parameter)" do
    headers = sign("GET", "https://examplebucket.s3.amazonaws.com/?lifecycle")
    assert_equal "fea454ca298b7da1c68078a5d1bdbfbbe0d65c699e0f91ac7a200a0136783543", signature_of(headers)
  end

  test "AWS example GET Bucket / list objects (sorted query parameters)" do
    headers = sign("GET", "https://examplebucket.s3.amazonaws.com/?max-keys=2&prefix=J")
    assert_equal "34b48302e7b5fa45bde8084f4b7868a86f0a534bc59db6670ed5711ef69dc6f7", signature_of(headers)
    # Order in the URL must not matter.
    reordered = sign("GET", "https://examplebucket.s3.amazonaws.com/?prefix=J&max-keys=2")
    assert_equal signature_of(headers), signature_of(reordered)
  end

  # --- Signing key derivation -----------------------------------------------

  test "AWS example signing key derivation" do
    iam = Storage::S3::Signer.new(access_key_id: ACCESS_KEY, secret_access_key: "wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY",
                                  region: "us-east-1", service: "iam")
    assert_equal "c4afb1cc5771d871763a393e44b703571b55cc28424d1a5e86da6ed3c154a4b9",
                 iam.signing_key(Time.utc(2015, 8, 30, 12, 36)).unpack1("H*")
  end

  # --- Encoding and host rules ----------------------------------------------

  test "uri_encode leaves unreserved characters alone and percent-encodes the rest" do
    assert_equal "AZaz09-_.~", Storage::S3::Signer.uri_encode("AZaz09-_.~")
    assert_equal "a%20b%2Bc%2Fd%3F%23%25", Storage::S3::Signer.uri_encode("a b+c/d?#%")
    assert_equal "%C3%BC", Storage::S3::Signer.uri_encode("ü")
  end

  test "encode_path keeps slashes as separators" do
    assert_equal "photos/2023/my%20cat.png", Storage::S3::Signer.encode_path("photos/2023/my cat.png")
  end

  test "includes a non-default port in the Host header (MinIO on :9000)" do
    assert_equal "localhost:9000", sign("GET", "http://localhost:9000/bucket/key")["Host"]
    assert_equal "example.com", sign("GET", "https://example.com/bucket/key")["Host"]
  end

  test "canonical headers are trimmed and collapse inner whitespace" do
    a = sign("GET", "https://examplebucket.s3.amazonaws.com/test.txt", headers: { "Range" => "  bytes=0-9  " })
    b = sign("GET", "https://examplebucket.s3.amazonaws.com/test.txt", headers: { "Range" => "bytes=0-9" })
    assert_equal signature_of(a), signature_of(b)
  end
end
