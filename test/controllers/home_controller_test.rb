require "test_helper"

class HomeControllerTest < ActionDispatch::IntegrationTest
  test "renders public home page" do
    get root_path
    assert_response :success
    assert_includes response.body, "\"component\":\"Home/Index\""
    assert_includes response.body, "\"url\":\"/\""
  end
end
