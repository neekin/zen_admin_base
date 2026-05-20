class CreateAdminAuditLogs < ActiveRecord::Migration[8.1]
  def change
    create_table :admin_audit_logs do |t|
      t.references :actor, null: true, foreign_key: { to_table: :users }, index: false
      t.string :action, null: false
      t.references :auditable, polymorphic: true, null: true, index: false
      t.json :audited_changes, null: false, default: {}
      t.json :metadata, null: false, default: {}
      t.string :request_id
      t.string :ip
      t.text :user_agent

      t.timestamps
    end

    add_index :admin_audit_logs, %i[auditable_type auditable_id created_at]
    add_index :admin_audit_logs, %i[actor_id created_at]
    add_index :admin_audit_logs, %i[action created_at]
  end
end
