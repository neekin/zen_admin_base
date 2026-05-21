class User < ApplicationRecord
  has_secure_password

  has_many :user_roles, dependent: :destroy
  has_many :roles, through: :user_roles
  has_many :permissions, -> { distinct }, through: :roles
  has_many :auth_identities, dependent: :destroy
  has_many :user_notifications, dependent: :destroy
  has_many :api_refresh_tokens, dependent: :destroy

  before_validation :normalize_email
  before_validation :normalize_username
  after_create_commit :ensure_password_identity!

  validates :name, presence: true
  validates :email, presence: true, uniqueness: { case_sensitive: false }, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :username, presence: true, uniqueness: { case_sensitive: false }, length: { in: 3..32 },
                       format: { with: /\A[a-z0-9][a-z0-9_.-]*\z/, message: "仅支持小写字母、数字、点、下划线和短横线" }

  scope :active, -> { where(active: true) }

  def self.find_for_login(login)
    normalized = login.to_s.strip.downcase
    return if normalized.blank?

    where("lower(email) = :value OR lower(username) = :value", value: normalized).first
  end

  def active_for_authentication?
    active?
  end

  def super_admin?
    roles.exists?(key: "super_admin")
  end

  def permission_keys
    return Permission.pluck(:key) if super_admin?

    permissions.pluck(:key)
  end

  def can_manage?(resource, action)
    super_admin? || permission_keys.include?("#{resource}.#{action}")
  end

  private

  def normalize_email
    self.email = email.to_s.strip.downcase
  end

  def normalize_username
    self.username = username.to_s.strip.downcase
  end

  def ensure_password_identity!
    auth_identities.find_or_create_by!(provider: "password") do |identity|
      identity.uid = "user-#{id}"
      identity.meta = { login_methods: %w[username email] }
      identity.linked_at = Time.current
    end
  end
end
