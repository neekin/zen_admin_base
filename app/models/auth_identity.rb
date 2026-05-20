class AuthIdentity < ApplicationRecord
  PROVIDERS = %w[password github google wechat phone].freeze

  belongs_to :user

  before_validation :normalize_provider
  before_validation :assign_linked_at

  validates :provider, presence: true, inclusion: { in: PROVIDERS }
  validates :uid, presence: true
  validates :uid, uniqueness: { scope: :provider }
  validates :provider, uniqueness: { scope: :user_id }

  scope :recent, -> { order(linked_at: :desc, created_at: :desc) }

  private

  def normalize_provider
    self.provider = provider.to_s.strip.downcase
  end

  def assign_linked_at
    self.linked_at ||= Time.current
  end
end
