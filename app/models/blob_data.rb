# Row in the Database storage backend's table. Only Storage::DatabaseAdapter
# should use this model; the rest of the app goes through the storage interface.
#
# Lives in the app database by default, or in a separate database when
# DB_STORAGE_URL is set (see BlobStorageRecord).
class BlobData < BlobStorageRecord
  self.table_name = "blob_data"
  self.primary_key = "blob_id"
end
