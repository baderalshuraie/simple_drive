require "test_helper"

class BlobTest < ActiveSupport::TestCase
  def build_blob(**attrs)
    Blob.new({ id: "some/id", size: 3, backend: "local" }.merge(attrs))
  end

  test "valid with id, size and backend" do
    assert build_blob.valid?
  end

  test "requires an id" do
    assert_not build_blob(id: "").valid?
  end

  test "rejects ids longer than 1024 bytes" do
    assert build_blob(id: "a" * 1024).valid?
    assert_not build_blob(id: "a" * 1025).valid?
  end

  test "size must be a non-negative integer" do
    assert_not build_blob(size: -1).valid?
    assert build_blob(size: 0).valid?
  end

  test "the database enforces unique ids" do
    build_blob.save!
    assert_raises(ActiveRecord::RecordNotUnique) { build_blob.save! }
  end

  test "has no column for the data itself" do
    assert_equal %w[backend created_at id size], Blob.column_names.sort
  end
end
