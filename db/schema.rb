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

ActiveRecord::Schema[8.1].define(version: 2026_12_16_023000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "chats", force: :cascade do |t|
    t.bigint "input_id"
    t.string "title"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.jsonb "report_draft", default: {}, null: false
    t.index ["input_id"], name: "index_chats_on_input_id"
    t.index ["user_id"], name: "index_chats_on_user_id"
  end

  create_table "inputs", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.integer "tax_year"
    t.integer "employer_count"
    t.boolean "has_other_income"
    t.jsonb "monthly_payroll"
    t.jsonb "extra_income"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "annual_taxable_income_clp"
    t.bigint "annual_tax_withheld_clp"
    t.index ["user_id"], name: "index_inputs_on_user_id"
  end

  create_table "messages", force: :cascade do |t|
    t.bigint "chat_id", null: false
    t.string "role"
    t.text "content"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["chat_id"], name: "index_messages_on_chat_id"
  end

  create_table "outputs", force: :cascade do |t|
    t.bigint "chat_id"
    t.integer "tax_year"
    t.jsonb "inputs_snapshot"
    t.string "rules_version"
    t.integer "calculated_tax_clp"
    t.integer "withheld_tax_clp"
    t.jsonb "breakdown"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "input_id", null: false
    t.index ["chat_id"], name: "index_outputs_on_chat_id"
    t.index ["input_id"], name: "index_outputs_on_input_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at"
    t.datetime "remember_created_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
  end

  add_foreign_key "chats", "inputs"
  add_foreign_key "chats", "users"
  add_foreign_key "inputs", "users"
  add_foreign_key "messages", "chats"
  add_foreign_key "outputs", "chats"
  add_foreign_key "outputs", "inputs"
end
