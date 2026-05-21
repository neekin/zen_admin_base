require "test_helper"

class Api::V1::AuthControllerTest < ActionDispatch::IntegrationTest
  test "creates jwt token with username login" do
    post api_v1_auth_login_path, params: {
      login: users(:one).username,
      password: "password123"
    }

    assert_response :success
    payload = JSON.parse(response.body)

    assert_equal "Bearer", payload.fetch("tokenType")
    assert_equal users(:one).id, JsonWebToken.decode(payload.fetch("token")).fetch("sub")
    assert_equal users(:one).username, payload.dig("user", "username")
    assert payload.fetch("refreshToken").present?
    assert payload.fetch("refreshExpiresAt").present?
  end

  test "rejects invalid login" do
    post api_v1_auth_login_path, params: {
      login: users(:one).username,
      password: "wrong-password"
    }

    assert_response :unauthorized
    assert_equal "invalid_login", JSON.parse(response.body).fetch("error")
  end

  test "refreshes access token and rotates refresh token" do
    post api_v1_auth_login_path, params: {
      login: users(:one).username,
      password: "password123"
    }
    initial_payload = JSON.parse(response.body)
    old_refresh_token = initial_payload.fetch("refreshToken")

    post api_v1_auth_refresh_path, params: { refreshToken: old_refresh_token }

    assert_response :success
    refreshed_payload = JSON.parse(response.body)
    assert refreshed_payload.fetch("token").present?
    assert refreshed_payload.fetch("refreshToken").present?
    assert_not_equal old_refresh_token, refreshed_payload.fetch("refreshToken")
  end

  test "reused refresh token is rejected after rotation" do
    post api_v1_auth_login_path, params: {
      login: users(:one).username,
      password: "password123"
    }
    initial_payload = JSON.parse(response.body)
    old_refresh_token = initial_payload.fetch("refreshToken")

    post api_v1_auth_refresh_path, params: { refreshToken: old_refresh_token }
    assert_response :success
    new_refresh_token = JSON.parse(response.body).fetch("refreshToken")

    post api_v1_auth_refresh_path, params: { refreshToken: old_refresh_token }
    assert_response :unauthorized
    assert_equal "refresh_token_reused", JSON.parse(response.body).fetch("error")
    reused_family_id = ApiRefreshToken.where(user: users(:one)).where.not(reuse_detected_at: nil).first.family_id
    assert_equal 0, ApiRefreshToken.where(family_id: reused_family_id, revoked_at: nil).count

    post api_v1_auth_refresh_path, params: { refreshToken: new_refresh_token }
    assert_response :unauthorized
    assert_equal "refresh_token_revoked", JSON.parse(response.body).fetch("error")
  end

  test "logout revokes refresh token" do
    post api_v1_auth_login_path, params: {
      login: users(:one).username,
      password: "password123"
    }
    payload = JSON.parse(response.body)
    refresh_token = payload.fetch("refreshToken")

    delete api_v1_auth_logout_path, params: { refreshToken: refresh_token }
    assert_response :no_content

    post api_v1_auth_refresh_path, params: { refreshToken: refresh_token }
    assert_response :unauthorized
    assert_equal "refresh_token_revoked", JSON.parse(response.body).fetch("error")
  end

  test "returns current api user from bearer token" do
    get api_v1_auth_me_path, headers: bearer_headers(users(:one))

    assert_response :success
    payload = JSON.parse(response.body)
    assert_equal users(:one).id, payload.dig("user", "id")
    assert_includes payload.dig("user", "roleKeys"), "super_admin"
  end

  test "requires bearer token for current api user" do
    get api_v1_auth_me_path

    assert_response :unauthorized
    payload = JSON.parse(response.body)
    assert_equal "unauthorized", payload.fetch("error")
    assert payload.fetch("requestId").present?
  end

  private

  def bearer_headers(user)
    { "Authorization" => "Bearer #{JsonWebToken.encode(sub: user.id)}" }
  end
end
