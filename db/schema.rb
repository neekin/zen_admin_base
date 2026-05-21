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

ActiveRecord::Schema[8.1].define(version: 2026_05_21_020000) do
  create_table "admin_audit_logs", force: :cascade do |t|
    t.string "action", null: false
    t.integer "actor_id"
    t.integer "auditable_id"
    t.string "auditable_type"
    t.json "audited_changes", default: {}, null: false
    t.datetime "created_at", null: false
    t.string "ip"
    t.json "metadata", default: {}, null: false
    t.string "request_id"
    t.datetime "updated_at", null: false
    t.text "user_agent"
    t.index ["action", "created_at"], name: "index_admin_audit_logs_on_action_and_created_at"
    t.index ["actor_id", "created_at"], name: "index_admin_audit_logs_on_actor_id_and_created_at"
    t.index ["auditable_type", "auditable_id", "created_at"], name: "idx_on_auditable_type_auditable_id_created_at_b18df012dc"
  end

  create_table "api_endpoint_tags", force: :cascade do |t|
    t.integer "api_endpoint_id", null: false
    t.datetime "created_at", null: false
    t.integer "tag_id", null: false
    t.datetime "updated_at", null: false
    t.index ["api_endpoint_id", "tag_id"], name: "index_api_endpoint_tags_on_api_endpoint_id_and_tag_id", unique: true
    t.index ["api_endpoint_id"], name: "index_api_endpoint_tags_on_api_endpoint_id"
    t.index ["tag_id"], name: "index_api_endpoint_tags_on_tag_id"
  end

  create_table "api_endpoints", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "deleted_at"
    t.text "description"
    t.boolean "enabled", default: true, null: false
    t.string "http_method", null: false
    t.string "name", null: false
    t.string "path", null: false
    t.datetime "updated_at", null: false
    t.index ["deleted_at"], name: "index_api_endpoints_on_deleted_at"
    t.index ["http_method", "path"], name: "index_api_endpoints_on_http_method_and_path", unique: true
  end

  create_table "api_refresh_tokens", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.string "family_id", null: false
    t.datetime "last_used_at"
    t.string "last_used_ip"
    t.text "last_used_user_agent"
    t.datetime "reuse_detected_at"
    t.string "revoke_reason"
    t.datetime "revoked_at"
    t.string "rotated_to_token_digest"
    t.string "token_digest", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["expires_at"], name: "index_api_refresh_tokens_on_expires_at"
    t.index ["family_id"], name: "index_api_refresh_tokens_on_family_id"
    t.index ["reuse_detected_at"], name: "index_api_refresh_tokens_on_reuse_detected_at"
    t.index ["revoked_at"], name: "index_api_refresh_tokens_on_revoked_at"
    t.index ["rotated_to_token_digest"], name: "index_api_refresh_tokens_on_rotated_to_token_digest"
    t.index ["token_digest"], name: "index_api_refresh_tokens_on_token_digest", unique: true
    t.index ["user_id"], name: "index_api_refresh_tokens_on_user_id"
  end

  create_table "auth_identities", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "linked_at", null: false
    t.json "meta", default: {}, null: false
    t.string "provider", null: false
    t.string "uid", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["provider", "uid"], name: "index_auth_identities_on_provider_and_uid", unique: true
    t.index ["user_id", "provider"], name: "index_auth_identities_on_user_id_and_provider", unique: true
    t.index ["user_id"], name: "index_auth_identities_on_user_id"
  end

  create_table "permissions", force: :cascade do |t|
    t.string "action", null: false
    t.datetime "created_at", null: false
    t.text "description"
    t.string "key", null: false
    t.string "name", null: false
    t.string "resource", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_permissions_on_key", unique: true
    t.index ["resource", "action"], name: "index_permissions_on_resource_and_action", unique: true
  end

  create_table "role_permissions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "permission_id", null: false
    t.integer "role_id", null: false
    t.datetime "updated_at", null: false
    t.index ["permission_id"], name: "index_role_permissions_on_permission_id"
    t.index ["role_id", "permission_id"], name: "index_role_permissions_on_role_id_and_permission_id", unique: true
    t.index ["role_id"], name: "index_role_permissions_on_role_id"
  end

  create_table "roles", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "description"
    t.string "key", null: false
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_roles_on_key", unique: true
  end

  create_table "tags", force: :cascade do |t|
    t.string "color", default: "#0094ff", null: false
    t.datetime "created_at", null: false
    t.datetime "deleted_at"
    t.text "description"
    t.string "key", null: false
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.index ["deleted_at"], name: "index_tags_on_deleted_at"
    t.index ["key"], name: "index_tags_on_key", unique: true
  end

  create_table "user_notifications", force: :cascade do |t|
    t.text "body"
    t.datetime "created_at", null: false
    t.string "kind", default: "info", null: false
    t.json "metadata", default: {}, null: false
    t.datetime "read_at"
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["user_id", "created_at"], name: "index_user_notifications_on_user_id_and_created_at"
    t.index ["user_id", "read_at"], name: "index_user_notifications_on_user_id_and_read_at"
    t.index ["user_id"], name: "index_user_notifications_on_user_id"
  end

  create_table "user_roles", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "role_id", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["role_id"], name: "index_user_roles_on_role_id"
    t.index ["user_id", "role_id"], name: "index_user_roles_on_user_id_and_role_id", unique: true
    t.index ["user_id"], name: "index_user_roles_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.string "email", null: false
    t.datetime "last_sign_in_at"
    t.string "name", null: false
    t.string "password_digest", null: false
    t.datetime "updated_at", null: false
    t.string "username", null: false
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["username"], name: "index_users_on_username", unique: true
  end

  add_foreign_key "admin_audit_logs", "users", column: "actor_id"
  add_foreign_key "api_endpoint_tags", "api_endpoints"
  add_foreign_key "api_endpoint_tags", "tags"
  add_foreign_key "api_refresh_tokens", "users"
  add_foreign_key "auth_identities", "users"
  add_foreign_key "role_permissions", "permissions"
  add_foreign_key "role_permissions", "roles"
  add_foreign_key "user_notifications", "users"
  add_foreign_key "user_roles", "roles"
  add_foreign_key "user_roles", "users"
end
