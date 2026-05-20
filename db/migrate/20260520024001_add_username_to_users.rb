require "set"

class AddUsernameToUsers < ActiveRecord::Migration[8.1]
  class MigrationUser < ApplicationRecord
    self.table_name = "users"
  end

  def up
    add_column :users, :username, :string

    MigrationUser.reset_column_information
    backfill_usernames!

    change_column_null :users, :username, false
    add_index :users, :username, unique: true
  end

  def down
    remove_index :users, :username
    remove_column :users, :username
  end

  private

  def backfill_usernames!
    used_usernames = Set.new

    MigrationUser.find_each do |user|
      base_username = normalized_username_for(user)
      username = unique_username(base_username, used_usernames)
      user.update_columns(username: username)
      used_usernames << username
    end
  end

  def normalized_username_for(user)
    from_email = user.email.to_s.split("@").first
    from_name = user.name.to_s.parameterize(separator: "_")
    candidate = from_email.presence || from_name.presence || "user"
    sanitized = candidate.downcase.gsub(/[^a-z0-9_]/, "_").gsub(/_+/, "_")
    sanitized.gsub(/\A_+|_+\z/, "").presence || "user"
  end

  def unique_username(base, used_usernames)
    suffix = 0

    loop do
      candidate = suffix.zero? ? base : "#{base}_#{suffix}"
      return candidate unless used_usernames.include?(candidate)

      suffix += 1
    end
  end
end
