require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "normalizes email and username before validation" do
    user = User.create!(
      name: "Test User",
      email: "Test.User@Example.COM",
      username: "Test_User",
      password: "password123",
      password_confirmation: "password123"
    )

    assert_equal "test.user@example.com", user.email
    assert_equal "test_user", user.username
  end

  test "find_for_login supports username and email" do
    user = User.create!(
      name: "Lookup User",
      email: "lookup@example.com",
      username: "lookup_user",
      password: "password123",
      password_confirmation: "password123"
    )

    assert_equal user.id, User.find_for_login("lookup@example.com")&.id
    assert_equal user.id, User.find_for_login("LOOKUP_USER")&.id
    assert_nil User.find_for_login("")
  end

  test "creates password auth identity on create" do
    user = User.create!(
      name: "Identity User",
      email: "identity@example.com",
      username: "identity_user",
      password: "password123",
      password_confirmation: "password123"
    )

    identity = user.auth_identities.find_by(provider: "password")
    assert_not_nil identity
    assert_equal "user-#{user.id}", identity.uid
    assert_equal [ "username", "email" ], identity.meta["login_methods"]
  end
end
