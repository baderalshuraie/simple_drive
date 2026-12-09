require "test_helper"

class Storage::DatabaseAdapterTest < ActiveSupport::TestCase
  include StorageAdapterContract

  def adapter
    @adapter ||= Storage::DatabaseAdapter.new
  end

  test "writes to blob_data, not to the blobs metadata table" do
    assert_difference -> { BlobData.count } => 1, -> { Blob.count } => 0 do
      adapter.store("db/one", "bytes")
    end
    assert_equal "bytes", BlobData.find("db/one").data
  end

  test "wraps database errors in Storage::Error" do
    adapter.store("db/dup", "a")
    assert_raises(Storage::Error) { adapter.store("db/dup", "b") }
  end
end
