require "digest"
require "net/http"
require "openssl"
require "uri"

module Storage
  # Stores blobs in any S3-compatible service (AWS S3, MinIO, DigitalOcean
  # Spaces...) using only Net::HTTP and our own SigV4 signer. No S3 library.
  #
  # URLs are path-style, <endpoint>/<bucket>/<key>, which MinIO and most
  # S3-compatible servers support without DNS tricks.
  #
  # The object key is the SHA-256 of the id rather than the id itself. Ids are
  # arbitrary strings, and S3 implementations reject or rewrite some keys:
  # MinIO answers 400 for keys containing ".." or "//" segments, and keys are
  # capped at 1024 bytes. A hex digest is always a valid, fixed-length key, and
  # the original id is kept in the blobs table.
  class S3Adapter < Adapter
    NETWORK_ERRORS = [ SocketError, SystemCallError, IOError, Timeout::Error, OpenSSL::SSL::SSLError, Net::HTTPBadResponse ].freeze

    attr_reader :endpoint, :bucket

    def self.from_env(env = ENV)
      new(
        endpoint: require_env(env, "S3_ENDPOINT"),
        bucket: require_env(env, "S3_BUCKET"),
        region: env["S3_REGION"].presence || "us-east-1",
        access_key_id: require_env(env, "S3_ACCESS_KEY_ID"),
        secret_access_key: require_env(env, "S3_SECRET_ACCESS_KEY")
      )
    end

    def initialize(endpoint:, bucket:, region:, access_key_id:, secret_access_key:, open_timeout: 5, read_timeout: 30)
      @endpoint = endpoint.chomp("/")
      @bucket = bucket
      @open_timeout = open_timeout
      @read_timeout = read_timeout
      @signer = S3::Signer.new(access_key_id: access_key_id, secret_access_key: secret_access_key, region: region)
    end

    # PUT Object
    def store(id, data)
      response = request(Net::HTTP::Put, id, body: data)
      raise Error, "S3 PUT failed: #{describe(response)}" unless response.is_a?(Net::HTTPSuccess)
    end

    # GET Object
    def retrieve(id)
      response = request(Net::HTTP::Get, id)
      case response
      when Net::HTTPSuccess then response.body.to_s.b
      when Net::HTTPNotFound then raise NotFoundError, "S3 object for blob #{id.inspect} not found"
      else raise Error, "S3 GET failed: #{describe(response)}"
      end
    end

    def object_key(id)
      Digest::SHA256.hexdigest(id)
    end

    def object_uri(id)
      URI("#{endpoint}/#{S3::Signer.uri_encode(bucket)}/#{object_key(id)}")
    end

    private

    def request(request_class, id, body: nil)
      uri = object_uri(id)
      extra = body ? { "Content-Type" => "application/octet-stream" } : {}
      headers = @signer.sign(
        method: request_class::METHOD,
        uri: uri,
        headers: extra,
        payload_hash: OpenSSL::Digest::SHA256.hexdigest(body || "")
      )

      http_request = request_class.new(uri, headers)
      http_request.body = body if body

      Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https",
                      open_timeout: @open_timeout, read_timeout: @read_timeout) do |http|
        http.request(http_request)
      end
    rescue *NETWORK_ERRORS => e
      raise Error, "S3 request to #{uri.host} failed: #{e.class}: #{e.message}"
    end

    # S3 errors come back as XML: <Error><Code>AccessDenied</Code>...</Error>
    def describe(response)
      code = response.body.to_s[%r{<Code>(.*?)</Code>}, 1]
      [ response.code, code ].compact.join(" ")
    end
  end
end
