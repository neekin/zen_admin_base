require "test_helper"

class UserNotificationTest < ActiveSupport::TestCase
  test "defaults kind and exposes payload" do
    user = User.create!(
      name: "Notification User",
      email: "notification@example.com",
      username: "notification_user",
      password: "password123",
      password_confirmation: "password123"
    )

    notification = user.user_notifications.create!(title: "测试通知", body: "内容")
    payload = notification.payload

    assert_equal "info", notification.kind
    assert_equal "测试通知", payload[:title]
    assert_equal "内容", payload[:body]
  end
end
