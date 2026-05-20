class NotificationsController < ApplicationController
  def mark_all_read
    current_user.user_notifications.unread.update_all(read_at: Time.current, updated_at: Time.current)
    render json: { unreadCount: 0 }
  end
end
