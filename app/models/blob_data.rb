# Row in the Database storage backend's table. Only Storage::DatabaseAdapter
# should use this model; the rest of the app goes through the storage interface.
class BlobData < ApplicationRecord
  self.table_name = "blob_data"
  self.primary_key = "blob_id"
end
