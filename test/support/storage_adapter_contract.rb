# Shared tests every storage adapter must pass. An adapter test includes this
# module and defines `adapter` (a ready-to-use instance). This is how we check
# that all backends really are interchangeable behind one interface.
module StorageAdapterContract
  def test_contract_round_trips_bytes
    adapter.store("contract/hello.txt", "Hello Simple Storage World!")
    assert_equal "Hello Simple Storage World!", adapter.retrieve("contract/hello.txt")
  end

  def test_contract_is_binary_safe
    bytes = (0..255).map(&:chr).join.b * 4
    adapter.store("contract/binary", bytes)
    retrieved = adapter.retrieve("contract/binary")
    assert_equal bytes, retrieved
    assert_equal Encoding::BINARY, retrieved.encoding
  end

  def test_contract_handles_unusual_ids
    [ "a/b/c.txt", "with spaces & symbols?#%", "ünïcödé/ملف", "550e8400-e29b-41d4-a716-446655440000" ].each do |id|
      adapter.store(id, "data for #{id}".b)
      assert_equal "data for #{id}".b, adapter.retrieve(id)
    end
  end

  def test_contract_keeps_blobs_separate
    adapter.store("contract/one", "1")
    adapter.store("contract/two", "2")
    assert_equal "1", adapter.retrieve("contract/one")
    assert_equal "2", adapter.retrieve("contract/two")
  end

  def test_contract_missing_blob_raises_not_found
    assert_raises(Storage::NotFoundError) { adapter.retrieve("contract/does-not-exist") }
  end
end
