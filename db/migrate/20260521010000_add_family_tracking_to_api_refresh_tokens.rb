require "securerandom"

class AddFamilyTrackingToApiRefreshTokens < ActiveRecord::Migration[8.1]
  def up
    add_column :api_refresh_tokens, :family_id, :string
    add_column :api_refresh_tokens, :rotated_to_token_digest, :string
    add_column :api_refresh_tokens, :reuse_detected_at, :datetime

    ApiRefreshToken.reset_column_information
    ApiRefreshToken.find_each do |token|
      token.update_columns(family_id: SecureRandom.uuid)
    end

    change_column_null :api_refresh_tokens, :family_id, false
    add_index :api_refresh_tokens, :family_id
    add_index :api_refresh_tokens, :rotated_to_token_digest
    add_index :api_refresh_tokens, :reuse_detected_at
  end

  def down
    remove_index :api_refresh_tokens, :reuse_detected_at
    remove_index :api_refresh_tokens, :rotated_to_token_digest
    remove_index :api_refresh_tokens, :family_id
    remove_column :api_refresh_tokens, :reuse_detected_at
    remove_column :api_refresh_tokens, :rotated_to_token_digest
    remove_column :api_refresh_tokens, :family_id
  end
end
