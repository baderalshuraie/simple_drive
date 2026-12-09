require "test_helper"

class StorageTest < ActiveSupport::TestCase
  test "builds the adapter named by STORAGE_BACKEND" do
    with_env("STORAGE_BACKEND" => "local", "LOCAL_STORAGE_PATH" => "tmp/blobs") do
      assert_instance_of Storage::LocalAdapter, Storage.adapter
    end
  end

  test "defaults to the local backend" do
    with_env("STORAGE_BACKEND" => nil, "LOCAL_STORAGE_PATH" => "tmp/blobs") do
      assert_equal "local", Storage.backend_name
    end
  end

  test "rejects unknown backends" do
    error = assert_raises(Storage::ConfigurationError) { Storage.adapter("dropbox") }
    assert_match "dropbox", error.message
  end

  test "every registered adapter implements the interface" do
    Storage::ADAPTERS.each_value do |class_name|
      klass = class_name.constantize
      assert klass < Storage::Adapter, "#{class_name} must inherit from Storage::Adapter"
      %i[store retrieve].each do |m|
        assert_equal klass, klass.instance_method(m).owner, "#{class_name} must implement ##{m}"
      end
      assert klass.singleton_class.instance_method(:from_env).owner == klass.singleton_class,
             "#{class_name} must implement .from_env"
    end
  end
end
