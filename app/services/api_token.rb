require "digest"
require "openssl"

# The single bearer token clients must present. It is read from the
# API_TOKEN environment variable, falling back to Rails encrypted credentials
# (api_token), and is never hard-coded. If neither is set, every request is
# rejected (fail closed).
module ApiToken
  def self.expected
    ENV["API_TOKEN"].presence || Rails.application.credentials.api_token.presence
  end

  # Constant-time comparison. Both sides are hashed first so the strings being
  # compared always have the same length; otherwise the length check itself
  # would leak how long the real token is.
  def self.valid?(token)
    expected = self.expected
    return false if expected.blank? || token.blank?

    OpenSSL.fixed_length_secure_compare(Digest::SHA256.digest(token), Digest::SHA256.digest(expected))
  end
end
