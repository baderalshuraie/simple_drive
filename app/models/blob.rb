# Metadata for one stored blob: its id, size in bytes, which backend holds the
# bytes, and when it was created. The data itself is never stored here.
class Blob < ApplicationRecord
  MAX_ID_LENGTH = 1024 # bytes; also the S3 object-key limit

  validates :id, presence: true
  validate :id_within_length_limit
  validates :size, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :backend, presence: true

  private

  def id_within_length_limit
    return if id.nil? || id.bytesize <= MAX_ID_LENGTH

    errors.add(:id, "is too long (maximum is #{MAX_ID_LENGTH} bytes)")
  end
end
