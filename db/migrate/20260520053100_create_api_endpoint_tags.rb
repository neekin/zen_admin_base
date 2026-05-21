class CreateApiEndpointTags < ActiveRecord::Migration[8.1]
  def change
    create_table :api_endpoint_tags do |t|
      t.references :api_endpoint, null: false, foreign_key: true
      t.references :tag, null: false, foreign_key: true

      t.timestamps
    end

    add_index :api_endpoint_tags, [ :api_endpoint_id, :tag_id ], unique: true
  end
end
