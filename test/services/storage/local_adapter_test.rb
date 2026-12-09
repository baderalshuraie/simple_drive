require "test_helper"

class Storage::LocalAdapterTest < ActiveSupport::TestCase
  include StorageAdapterContract

  attr_reader :adapter

  setup do
    @dir = Dir.mktmpdir("simple-drive-local")
    @adapter = Storage::LocalAdapter.new(root: @dir)
  end

  teardown { FileUtils.rm_rf(@dir) }

  test "stores files under a hash of the id, inside the root" do
    adapter.store("a/b/c.txt", "x")
    digest = Digest::SHA256.hexdigest("a/b/c.txt")
    assert File.exist?(File.join(@dir, digest[0, 2], digest[2, 2], digest))
  end

  test "path traversal ids never escape the root" do
    evil = [ "../../../etc/passwd", "/etc/passwd", "..", "a/../../b", "..\\..\\windows" ]
    evil.each do |id|
      path = adapter.path_for(id)
      assert path.start_with?(File.join(@dir, "")), "#{id.inspect} escaped to #{path}"
      adapter.store(id, "safe")
      assert_equal "safe", adapter.retrieve(id)
    end
  end

  test "leaves no temporary files behind" do
    adapter.store("x", "data")
    assert_empty Dir.glob(File.join(@dir, "**", "*.tmp-*"))
  end

  test "wraps filesystem errors in Storage::Error" do
    file = File.join(@dir, "not-a-dir")
    File.write(file, "")
    broken = Storage::LocalAdapter.new(root: file) # root is a file, so mkdir fails
    assert_raises(Storage::Error) { broken.store("x", "data") }
  end

  test ".from_env requires LOCAL_STORAGE_PATH and resolves it against Rails.root" do
    assert_raises(Storage::ConfigurationError) { Storage::LocalAdapter.from_env({}) }
    adapter = Storage::LocalAdapter.from_env("LOCAL_STORAGE_PATH" => "tmp/blobs")
    assert_equal Rails.root.join("tmp/blobs").to_s, adapter.root
  end
end
