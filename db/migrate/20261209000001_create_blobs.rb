# Metadata about every stored blob. The blob's bytes never live here; they
# live in whichever storage backend is recorded in `backend`.
class CreateBlobs < ActiveRecord::Migration[8.1]
  def change
    # The client-supplied id is the primary key, so the database itself
    # guarantees uniqueness (a duplicate insert raises RecordNotUnique -> 409).
    create_table :blobs, id: :string do |t|
      t.bigint :size, null: false
      t.string :backend, null: false
      # Blobs are immutable, so there is no updated_at.
      t.datetime :created_at, null: false
    end
  end
end
