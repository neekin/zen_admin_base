class AddDeletedAtToAdminResources < ActiveRecord::Migration[8.1]
  def change
    add_column :api_endpoints, :deleted_at, :datetime
    add_index :api_endpoints, :deleted_at

    add_column :tags, :deleted_at, :datetime
    add_index :tags, :deleted_at
  end
end
