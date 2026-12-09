module Storage
  # Stores blob bytes in the blob_data table (a binary column), which is
  # separate from the blobs metadata table.
  #
  # The table is reached through the BlobData model, so pointing it at a
  # different database later is a model-level change (Rails `connects_to`),
  # with nothing else in the app affected.
  class DatabaseAdapter < Adapter
    def self.from_env(_env = ENV)
      new
    end

    def initialize(model: BlobData)
      @model = model
    end

    def store(id, data)
      @model.create!(blob_id: id, data: data)
    rescue ActiveRecord::ActiveRecordError => e
      raise Error, "Database storage write failed: #{e.message}"
    end

    def retrieve(id)
      record = @model.find_by(blob_id: id)
      raise NotFoundError, "No database row for blob #{id.inspect}" unless record

      record.data.b
    rescue ActiveRecord::ActiveRecordError => e
      raise Error, "Database storage read failed: #{e.message}"
    end
  end
end
