# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_09_000002) do
  create_table "blob_data", primary_key: "blob_id", id: :string, force: :cascade do |t|
    t.binary "data", null: false
    t.datetime "created_at", null: false
  end

  create_table "blobs", id: :string, force: :cascade do |t|
    t.bigint "size", null: false
    t.string "backend", null: false
    t.datetime "created_at", null: false
  end
end
