require "test_helper"

class HomeControllerTest < ActionDispatch::IntegrationTest
  test "renders public home page" do
    get root_path
    assert_response :success
    assert_includes response.body, "业务前台从这里开始。"
    assert_includes response.body, "/admin"
    assert_includes response.body, "/api"
    assert_includes response.body, "public-body"
    refute_includes response.body, "inertia.tsx"
    refute_includes response.body, "\"component\":\"Home/Index\""
  end
end
