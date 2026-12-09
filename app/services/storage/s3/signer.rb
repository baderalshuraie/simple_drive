require "openssl"
require "uri"

module Storage
  module S3
    # AWS Signature Version 4, implemented by hand (no AWS SDK).
    #
    # Every S3 request carries an Authorization header proving the sender
    # knows the secret key, without sending the key. Signing has four steps:
    #
    #   1. Canonical request: method, path, query, headers and payload hash,
    #      normalised into one exact string so client and server build the
    #      same bytes.
    #   2. String to sign: algorithm, timestamp, credential scope
    #      (date/region/service/aws4_request) and the SHA-256 of step 1.
    #   3. Signing key: the secret key HMAC-chained through date, region,
    #      service and "aws4_request", so the key is scoped to one day,
    #      region and service.
    #   4. Signature: HMAC-SHA256(signing key, string to sign), hex-encoded,
    #      placed in the Authorization header with the credential and the
    #      list of signed headers.
    #
    # Reference: https://docs.aws.amazon.com/AmazonS3/latest/API/sig-v4-header-based-auth.html
    class Signer
      ALGORITHM = "AWS4-HMAC-SHA256"
      EMPTY_PAYLOAD_HASH = OpenSSL::Digest::SHA256.hexdigest("")

      def initialize(access_key_id:, secret_access_key:, region:, service: "s3")
        @access_key_id = access_key_id
        @secret_access_key = secret_access_key
        @region = region
        @service = service
      end

      # Returns the headers to send: the given ones plus Host, X-Amz-Date,
      # X-Amz-Content-Sha256 and Authorization. Every returned header is signed.
      #
      #   uri          - URI with an already-encoded path (see .encode_path)
      #   payload_hash - hex SHA-256 of the request body
      def sign(method:, uri:, payload_hash:, headers: {}, time: Time.now)
        time = time.utc
        signed = headers.merge(
          "Host" => host_header(uri),
          "X-Amz-Date" => amz_date(time),
          "X-Amz-Content-Sha256" => payload_hash
        )

        canonical = canonical_request(method: method, uri: uri, headers: signed, payload_hash: payload_hash)
        sig = signature(time: time, canonical_request: canonical)

        signed.merge(
          "Authorization" => "#{ALGORITHM} Credential=#{@access_key_id}/#{credential_scope(time)}, " \
                             "SignedHeaders=#{signed_header_names(signed)}, Signature=#{sig}"
        )
      end

      # Step 1.
      def canonical_request(method:, uri:, headers:, payload_hash:)
        [
          method.to_s.upcase,
          uri.path.empty? ? "/" : uri.path, # S3: the path is encoded once, as sent
          canonical_query_string(uri.query),
          canonical_headers(headers),
          signed_header_names(headers),
          payload_hash
        ].join("\n")
      end

      # Step 2.
      def string_to_sign(time:, canonical_request:)
        time = time.utc
        [
          ALGORITHM,
          amz_date(time),
          credential_scope(time),
          OpenSSL::Digest::SHA256.hexdigest(canonical_request)
        ].join("\n")
      end

      # Step 3.
      def signing_key(time)
        k_date = hmac("AWS4#{@secret_access_key}", time.utc.strftime("%Y%m%d"))
        k_region = hmac(k_date, @region)
        k_service = hmac(k_region, @service)
        hmac(k_service, "aws4_request")
      end

      # Step 4.
      def signature(time:, canonical_request:)
        OpenSSL::HMAC.hexdigest("SHA256", signing_key(time), string_to_sign(time: time, canonical_request: canonical_request))
      end

      # SigV4 URI encoding: leave A-Z a-z 0-9 - _ . ~ alone and percent-encode
      # every other byte as %XX (uppercase hex, spaces as %20, never "+").
      def self.uri_encode(string)
        string.to_s.b.gsub(/[^A-Za-z0-9\-_.~]/n) { |byte| format("%%%02X", byte.ord) }
      end

      # Encode an object key for use in a URL path, keeping "/" as a separator.
      def self.encode_path(key)
        key.split("/", -1).map { |segment| uri_encode(segment) }.join("/")
      end

      private

      def credential_scope(time)
        "#{time.strftime('%Y%m%d')}/#{@region}/#{@service}/aws4_request"
      end

      def amz_date(time)
        time.strftime("%Y%m%dT%H%M%SZ")
      end

      # Header names lowercased, values trimmed with inner runs of spaces
      # collapsed, sorted by name, one "name:value" per line plus a final newline.
      def canonical_headers(headers)
        normalized_headers(headers).map { |name, value| "#{name}:#{value}\n" }.join
      end

      def signed_header_names(headers)
        normalized_headers(headers).map(&:first).join(";")
      end

      def normalized_headers(headers)
        headers.map { |name, value| [ name.to_s.downcase, value.to_s.strip.gsub(/\s+/, " ") ] }.sort
      end

      # Query parameters decoded, re-encoded strictly, sorted by name then
      # value. A parameter without a value ("?lifecycle") becomes "lifecycle=".
      def canonical_query_string(query)
        return "" if query.nil? || query.empty?

        query.split("&").map { |pair|
          name, value = pair.split("=", 2).map { |part| URI.decode_www_form_component(part.to_s) }
          [ self.class.uri_encode(name), self.class.uri_encode(value.to_s) ]
        }.sort.map { |name, value| "#{name}=#{value}" }.join("&")
      end

      # The Host header includes the port only when it is not the scheme's default.
      def host_header(uri)
        uri.port == uri.default_port ? uri.host : "#{uri.host}:#{uri.port}"
      end

      def hmac(key, data)
        OpenSSL::HMAC.digest("SHA256", key, data)
      end
    end
  end
end
