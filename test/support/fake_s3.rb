# An in-memory S3 server built on WebMock. It stores PUT bodies and serves
# them on GET, and it checks every request's SigV4 signature against the
# headers that were actually sent, so a request whose signed headers differ
# from what goes over the wire is rejected the way real S3 would reject it.
class FakeS3
  attr_reader :objects, :requests

  def initialize(test, endpoint:, bucket:, signer:)
    @test = test
    @signer = signer
    @objects = {}
    @requests = []
    pattern = %r{\A#{Regexp.escape(endpoint)}/#{Regexp.escape(bucket)}/}

    test.stub_request(:put, pattern).to_return { |req| handle(req) { put(req) } }
    test.stub_request(:get, pattern).to_return { |req| handle(req) { get(req) } }
  end

  private

  def handle(req)
    @requests << req
    return xml_error(403, "SignatureDoesNotMatch") unless valid_signature?(req)

    yield
  end

  def put(req)
    body = req.body.to_s.b
    return xml_error(400, "XAmzContentSHA256Mismatch") unless header(req, "x-amz-content-sha256") == OpenSSL::Digest::SHA256.hexdigest(body)

    objects[req.uri.path] = body
    { status: 200, body: "" }
  end

  def get(req)
    body = objects[req.uri.path]
    body ? { status: 200, body: body } : xml_error(404, "NoSuchKey")
  end

  def valid_signature?(req)
    auth = header(req, "authorization").to_s
    match = auth.match(/\AAWS4-HMAC-SHA256 Credential=[^,]+, SignedHeaders=([^,]+), Signature=(\h{64})\z/)
    return false unless match

    names = match[1].split(";")
    return false unless (%w[host x-amz-content-sha256 x-amz-date] - names).empty?

    sent = names.to_h { |name| [ name, header(req, name) ] }
    time = Time.strptime(sent["x-amz-date"], "%Y%m%dT%H%M%S%Z")
    canonical = @signer.canonical_request(method: req.method.to_s.upcase, uri: URI(req.uri.to_s),
                                          headers: sent, payload_hash: sent["x-amz-content-sha256"])
    @signer.signature(time: time, canonical_request: canonical) == match[2]
  end

  def header(req, name)
    req.headers.find { |key, _| key.downcase == name }&.last
  end

  def xml_error(status, code)
    { status: status, body: "<?xml version=\"1.0\"?><Error><Code>#{code}</Code></Error>" }
  end
end
