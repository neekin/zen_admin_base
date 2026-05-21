require "test_helper"

class GuidesControllerTest < ActionDispatch::IntegrationTest
  test "renders public guide page" do
    get guides_path

    assert_response :success
    assert_includes response.body, "从 0 到可二开的后台底座使用手册"
    assert_includes response.body, "README-DRIVEN GUIDE"
    assert_includes response.body, "/admin"
    assert_includes response.body, "/api/docs"
    refute_includes response.body, "inertia.tsx"
  end
end
