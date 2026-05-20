class CreateUserNotifications < ActiveRecord::Migration[8.1]
  def change
    create_table :user_notifications do |t|
      t.references :user, null: false, foreign_key: true
      t.string :kind, null: false, default: "info"
      t.string :title, null: false
      t.text :body
      t.json :metadata, null: false, default: {}
      t.datetime :read_at

      t.timestamps
    end

    add_index :user_notifications, %i[user_id read_at]
    add_index :user_notifications, %i[user_id created_at]
  end
end
