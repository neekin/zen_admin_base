module UserNotifications
  class Publisher
    class << self
      def deliver!(user:, title:, body: nil, kind: "info", metadata: {})
        notification = user.user_notifications.create!(
          kind: kind,
          title: title,
          body: body,
          metadata: metadata || {}
        )

        NotificationsChannel.broadcast_to(
          user,
          {
            event: "notification.created",
            notification: notification.payload,
            unreadCount: user.user_notifications.unread.count
          }
        )

        notification
      end
    end
  end
end
