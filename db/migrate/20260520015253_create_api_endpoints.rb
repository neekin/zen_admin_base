class CreateApiEndpoints < ActiveRecord::Migration[8.1]
  def change
    create_table :api_endpoints do |t|
      t.string :name, null: false
      t.string :path, null: false
      t.string :http_method, null: false
      t.text :description
      t.boolean :enabled, null: false, default: true

      t.timestamps
    end

    add_index :api_endpoints, [ :http_method, :path ], unique: true
  end
end
