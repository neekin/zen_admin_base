class UserNotification < ApplicationRecord
  KINDS = %w[info success warning error].freeze

  belongs_to :user

  before_validation :normalize_kind

  validates :kind, presence: true, inclusion: { in: KINDS }
  validates :title, presence: true

  scope :recent, -> { order(created_at: :desc) }
  scope :unread, -> { where(read_at: nil) }

  def mark_as_read!
    update!(read_at: Time.current) if read_at.nil?
  end

  def payload
    {
      id: id,
      kind: kind,
      title: title,
      body: body,
      metadata: metadata || {},
      readAt: read_at&.iso8601,
      createdAt: created_at.iso8601
    }
  end

  private

  def normalize_kind
    self.kind = kind.to_s.strip.downcase
    self.kind = "info" if kind.blank?
  end
end
