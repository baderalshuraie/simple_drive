# The same blob_data table, created in the separate blob_storage database when
# DB_STORAGE_URL is set. Reuses the primary migration so the table is defined
# in one place.
require_relative "../migrate/20261209000002_create_blob_data"
