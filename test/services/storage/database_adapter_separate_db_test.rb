require "test_helper"
require "open3"

# The database used by the Database backend is chosen when the app boots
# (config/database.yml reads DB_STORAGE_URL), so these tests boot the app in a
# subprocess with the variable set, exactly as a deployment would.
class Storage::DatabaseAdapterSeparateDbTest < ActiveSupport::TestCase
  setup do
    @dir = Dir.mktmpdir("simple-drive-blob-storage")
    @db_path = File.join(@dir, "blob_storage.sqlite3")
  end

  teardown { FileUtils.rm_rf(@dir) }

  test "with DB_STORAGE_URL set, blob bytes go to that separate database" do
    env = { "RAILS_ENV" => "test", "DB_STORAGE_URL" => "sqlite3:#{@db_path}" }
    rails!(env, "db:migrate:blob_storage")

    id = "separate/#{SecureRandom.hex(6)}" # unique, so leftovers from other runs can't interfere
    output = rails!(env, "runner", <<~RUBY)
      adapter = Storage.adapter("database")
      adapter.store(#{id.inspect}, "bytes in the other db")
      in_primary = ApplicationRecord.connection.select_value(
        "SELECT COUNT(*) FROM blob_data WHERE blob_id = #{ActiveRecord::Base.connection.quote(id)}")
      puts [BlobStorageRecord.separate_database?, BlobData.connection_db_config.name,
            adapter.retrieve(#{id.inspect}), in_primary].join("|")
    RUBY

    assert_equal "true|blob_storage|bytes in the other db|0", output.lines.last.strip

    # Read the separate database file directly, without the app.
    db = SQLite3::Database.new(@db_path)
    assert_equal [ [ id, "bytes in the other db" ] ], db.execute("SELECT blob_id, data FROM blob_data")
  ensure
    db&.close
  end

  test "without DB_STORAGE_URL, blob_data lives in the app database" do
    skip "DB_STORAGE_URL is set in this environment" if ENV["DB_STORAGE_URL"].present?

    assert_not BlobStorageRecord.separate_database?
    assert_equal "primary", BlobData.connection_db_config.name
    assert_equal ApplicationRecord.connection_db_config, BlobData.connection_db_config
  end

  private

  def rails!(env, *args)
    out, status = Open3.capture2e(env, Rails.root.join("bin/rails").to_s, *args, chdir: Rails.root.to_s)
    assert status.success?, "bin/rails #{args.first} failed:\n#{out}"
    out
  end
end
