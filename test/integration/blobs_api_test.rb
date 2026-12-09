require "test_helper"

class BlobsApiTest < ActionDispatch::IntegrationTest
  TOKEN = "test-token-123"
  HELLO = "SGVsbG8gU2ltcGxlIFN0b3JhZ2UgV29ybGQh" # "Hello Simple Storage World!" (27 bytes)

  setup do
    @storage_dir = Dir.mktmpdir("simple-drive-api")
    @saved_env = ENV.to_h.slice("API_TOKEN", "STORAGE_BACKEND", "LOCAL_STORAGE_PATH")
    ENV["API_TOKEN"] = TOKEN
    ENV["STORAGE_BACKEND"] = "database"
    ENV["LOCAL_STORAGE_PATH"] = @storage_dir
  end

  teardown do
    %w[API_TOKEN STORAGE_BACKEND LOCAL_STORAGE_PATH].each { |k| ENV.delete(k) }
    ENV.update(@saved_env)
    FileUtils.rm_rf(@storage_dir)
  end

  def auth(token = TOKEN)
    { "Authorization" => "Bearer #{token}" }
  end

  def create_blob(id:, data: HELLO, headers: auth)
    post "/v1/blobs", params: { id: id, data: data }, headers: headers, as: :json
  end

  def get_blob(path_id, headers: auth)
    get "/v1/blobs/#{path_id}", headers: headers
  end

  # --- happy path -----------------------------------------------------------

  test "stores and retrieves a blob in exactly the brief's format" do
    travel_to Time.utc(2023, 1, 22, 21, 37, 55) do
      create_blob(id: "any_valid_string_or_identifier")
    end
    assert_response :created

    get_blob("any_valid_string_or_identifier")
    assert_response :ok
    assert_equal(
      {
        "id" => "any_valid_string_or_identifier",
        "data" => HELLO,
        "size" => "27",
        "created_at" => "2023-01-22T21:37:55Z"
      },
      response.parsed_body
    )
  end

  test "create responds with the blob's metadata" do
    create_blob(id: "meta")
    body = response.parsed_body
    assert_equal "meta", body["id"]
    assert_equal "27", body["size"]
    assert_match(/\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ\z/, body["created_at"])
  end

  test "records metadata only; the bytes go to the storage backend" do
    create_blob(id: "tracked")
    blob = Blob.find("tracked")
    assert_equal 27, blob.size
    assert_equal "database", blob.backend
    assert_equal "Hello Simple Storage World!", BlobData.find("tracked").data
  end

  test "size counts decoded bytes, not Base64 characters" do
    bytes = Random.bytes(1000)
    create_blob(id: "random", data: Base64.strict_encode64(bytes))
    get_blob("random")
    assert_equal "1000", response.parsed_body["size"]
    assert_equal bytes, Base64.strict_decode64(response.parsed_body["data"])
  end

  test "ids can be paths, including dots and file extensions" do
    create_blob(id: "photos/2023/01/cat.png")
    get_blob("photos/2023/01/cat.png")
    assert_response :ok
    assert_equal "photos/2023/01/cat.png", response.parsed_body["id"]
  end

  test "ids with special characters work when URL-encoded" do
    id = "my files/report #1?.pdf"
    create_blob(id: id)
    get_blob(id.split("/").map { |s| ERB::Util.url_encode(s) }.join("/"))
    assert_response :ok
    assert_equal id, response.parsed_body["id"]
  end

  test "an empty blob is allowed" do
    create_blob(id: "empty", data: "")
    assert_response :created
    get_blob("empty")
    assert_equal({ "data" => "", "size" => "0" }, response.parsed_body.slice("data", "size"))
  end

  test "works the same with the local backend" do
    ENV["STORAGE_BACKEND"] = "local"
    create_blob(id: "../../escape/attempt")
    assert_response :created
    get_blob("../../escape/attempt".gsub(".", "%2E"))
    assert_response :ok
    assert_equal HELLO, response.parsed_body["data"]
    assert_equal "local", Blob.find("../../escape/attempt").backend
  end

  test "reads from the backend a blob was stored in, even after the config changes" do
    ENV["STORAGE_BACKEND"] = "local"
    create_blob(id: "old")
    ENV["STORAGE_BACKEND"] = "database"
    get_blob("old")
    assert_response :ok
    assert_equal HELLO, response.parsed_body["data"]
  end

  # --- errors ---------------------------------------------------------------

  test "missing blob is 404" do
    get_blob("nope")
    assert_response :not_found
    assert_equal({ "error" => "Blob not found" }, response.parsed_body)
  end

  test "duplicate id is 409 and the original data is kept" do
    create_blob(id: "dup")
    create_blob(id: "dup", data: Base64.strict_encode64("something else"))
    assert_response :conflict
    get_blob("dup")
    assert_equal HELLO, response.parsed_body["data"]
  end

  test "invalid Base64 is 422" do
    [ "not base64!!", "SGVsbG8", "SGVs\nbG8=", "SGVs bG8=", "====" ].each do |bad|
      create_blob(id: "bad-#{bad.hash}", data: bad)
      assert_response :unprocessable_content, "expected 422 for #{bad.inspect}"
      assert_equal "data is not valid Base64", response.parsed_body["error"]
    end
    assert_equal 0, Blob.count
  end

  test "missing or non-string fields are 422" do
    [ { data: HELLO }, { id: "", data: HELLO }, { id: 123, data: HELLO }, { id: "x" }, { id: "x", data: 42 } ].each do |body|
      post "/v1/blobs", params: body, headers: auth, as: :json
      assert_response :unprocessable_content, "expected 422 for #{body.inspect}"
    end
  end

  test "ids over 1024 bytes are 422" do
    create_blob(id: "a" * 1025)
    assert_response :unprocessable_content
    assert_match "too long", response.parsed_body["error"]
  end

  test "malformed JSON is 400" do
    post "/v1/blobs", params: +"{not json", headers: auth.merge("Content-Type" => "application/json")
    assert_response :bad_request
    assert_equal({ "error" => "Request body is not valid JSON" }, response.parsed_body)
  end

  test "if storing fails, no metadata row is left behind" do
    ENV["STORAGE_BACKEND"] = "local"
    blocker = File.join(@storage_dir, "file")
    File.write(blocker, "")
    ENV["LOCAL_STORAGE_PATH"] = blocker # a file, not a directory: every write fails

    create_blob(id: "doomed")
    assert_response :bad_gateway
    assert_equal({ "error" => "Storage backend error" }, response.parsed_body)
    assert_not Blob.exists?("doomed")
  end

  test "metadata without stored bytes is reported as a storage error" do
    Blob.create!(id: "orphan", size: 3, backend: "database")
    get_blob("orphan")
    assert_response :bad_gateway
  end

  test "an unknown backend is a 500 configuration error and stores nothing" do
    ENV["STORAGE_BACKEND"] = "dropbox"
    create_blob(id: "x")
    assert_response :internal_server_error
    assert_equal 0, Blob.count
  end

  # --- authentication -------------------------------------------------------

  test "both endpoints require a token" do
    create_blob(id: "x", headers: {})
    assert_response :unauthorized
    assert_equal 'Bearer realm="Application"', response.headers["WWW-Authenticate"]
    assert_equal({ "error" => "Unauthorized" }, response.parsed_body)

    get_blob("x", headers: {})
    assert_response :unauthorized
    assert_equal 0, Blob.count
  end

  test "a wrong token is rejected" do
    create_blob(id: "x", headers: auth("wrong"))
    assert_response :unauthorized
    get_blob("x", headers: auth("#{TOKEN}x"))
    assert_response :unauthorized
  end

  test "other auth schemes are rejected" do
    create_blob(id: "x", headers: { "Authorization" => ActionController::HttpAuthentication::Basic.encode_credentials("u", TOKEN) })
    assert_response :unauthorized
  end

  test "with no token configured, everything is rejected (fail closed)" do
    ENV.delete("API_TOKEN")
    create_blob(id: "x", headers: auth(""))
    assert_response :unauthorized
    create_blob(id: "x")
    assert_response :unauthorized
  end

  test "unknown routes are not exposed" do
    get "/up"
    assert_response :not_found
  end
end
