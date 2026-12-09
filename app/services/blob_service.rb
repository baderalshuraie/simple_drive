# Coordinates the two halves of a blob: the metadata row (blobs table) and the
# bytes (whichever storage backend is configured). Works with raw bytes only;
# Base64 is an HTTP concern handled by the controller.
class BlobService
  def initialize(backend: Storage.backend_name)
    @backend = backend
  end

  # Inserting the metadata row first claims the id: the primary key makes a
  # concurrent duplicate fail with RecordNotUnique before any bytes are
  # written, so an existing blob is never overwritten. The bytes are then
  # stored inside the same transaction, so if storing raises, the metadata row
  # is rolled back and no orphan row is left behind.
  def create(id:, data:)
    adapter = Storage.adapter(@backend) # fail on bad config before touching the DB

    Blob.transaction do
      blob = Blob.create!(id: id, size: data.bytesize, backend: @backend)
      adapter.store(id, data)
      blob
    end
  end

  # Returns [blob, bytes]. Reads from the backend recorded on the blob, not
  # the currently configured one, so blobs stay readable after the
  # configuration changes.
  def find(id)
    blob = Blob.find(id)
    [ blob, Storage.adapter(blob.backend).retrieve(id) ]
  end
end
