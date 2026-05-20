class BackfillPasswordAuthIdentities < ActiveRecord::Migration[8.1]
  class MigrationUser < ApplicationRecord
    self.table_name = "users"
  end

  class MigrationAuthIdentity < ApplicationRecord
    self.table_name = "auth_identities"
  end

  def up
    MigrationUser.find_each do |user|
      MigrationAuthIdentity.find_or_create_by!(user_id: user.id, provider: "password") do |identity|
        identity.uid = "user-#{user.id}"
        identity.meta = { login_methods: %w[username email] }
        identity.linked_at = Time.current
      end
    end
  end

  def down
    MigrationAuthIdentity.where(provider: "password").delete_all
  end
end
