# Storage table used only by the Database storage backend. It is deliberately
# separate from `blobs` (and has no foreign key to it): conceptually it is an
# external store that happens to live in the same database.
class CreateBlobData < ActiveRecord::Migration[8.1]
  def change
    create_table :blob_data, primary_key: :blob_id, id: :string do |t|
      t.binary :data, null: false
      t.datetime :created_at, null: false
    end
  end
end
