# Base class for the Database storage backend's tables.
#
# By default it shares the app database (it behaves like ApplicationRecord).
# When DB_STORAGE_URL is set, config/database.yml defines a second database,
# "blob_storage", and this class connects to it with Rails' multiple-database
# support. Every subclass (BlobData) then reads and writes there, and nothing
# else in the app needs to change.
class BlobStorageRecord < ActiveRecord::Base
  self.abstract_class = true

  def self.separate_database?
    ActiveRecord::Base.configurations.configs_for(env_name: Rails.env, name: "blob_storage").present?
  end

  connects_to database: { writing: :blob_storage } if separate_database?
end
