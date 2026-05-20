require "test_helper"

class SessionsControllerTest < ActionDispatch::IntegrationTest
  test "can login with username" do
    post login_path, params: {
      session: {
        login: users(:one).username,
        password: "password123"
      }
    }

    assert_redirected_to admin_root_path

    get admin_root_path
    assert_response :success
  end

  test "keeps compatibility with legacy email field" do
    post login_path, params: {
      session: {
        email: users(:one).email,
        password: "password123"
      }
    }

    assert_redirected_to admin_root_path
  end
end
