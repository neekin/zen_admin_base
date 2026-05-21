class ApiRefreshToken < ApplicationRecord
  belongs_to :user

  validates :token_digest, presence: true, uniqueness: true
  validates :family_id, presence: true
  validates :expires_at, presence: true

  scope :active, -> { where(revoked_at: nil).where("expires_at > ?", Time.current) }
  scope :family, ->(family_id) { where(family_id: family_id) }

  def active?
    revoked_at.nil? && expires_at.future?
  end

  def revoke!(reason: nil)
    update!(revoked_at: Time.current, revoke_reason: reason.to_s.presence)
  end
end
