require "test_helper"

# The full HTTP round trip with each backend, switched only by
# STORAGE_BACKEND: the controller code is identical for all four.
class ApiLiveTest < ActionDispatch::IntegrationTest
  include LiveTestHelper

  LIVE_DEFAULTS = {
    "S3_ENDPOINT" => "http://localhost:9000", "S3_BUCKET" => "simple-drive", "S3_REGION" => "us-east-1",
    "S3_ACCESS_KEY_ID" => "minioadmin", "S3_SECRET_ACCESS_KEY" => "minioadmin",
    "FTP_HOST" => "localhost", "FTP_PORT" => "21", "FTP_USER" => "ftpuser", "FTP_PASSWORD" => "ftppass"
  }.freeze

  setup do
    @dir = Dir.mktmpdir
    @env = LIVE_DEFAULTS.to_h { |k, v| [ k, ENV[k].presence || v ] }
                        .merge("API_TOKEN" => "live-token", "LOCAL_STORAGE_PATH" => @dir)
  end

  teardown { FileUtils.rm_rf(@dir) }

  %w[s3 database local ftp].each do |backend|
    test "POST then GET through the #{backend} backend" do
      with_env(@env.merge("STORAGE_BACKEND" => backend)) do
        id = unique_id("#{backend}/report.pdf")
        bytes = Random.bytes(4096)
        headers = { "Authorization" => "Bearer live-token" }

        post "/v1/blobs", params: { id: id, data: Base64.strict_encode64(bytes) }, headers: headers, as: :json
        assert_response :created
        assert_equal backend, Blob.find(id).backend

        get "/v1/blobs/#{id}", headers: headers
        assert_response :ok
        assert_equal bytes, Base64.strict_decode64(response.parsed_body["data"])
        assert_equal "4096", response.parsed_body["size"]
      end
    end
  end
end
