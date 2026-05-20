require "test_helper"

class PermissionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    login_as_admin
  end

  test "renders generic crud page for permissions" do
    get permissions_path
    assert_response :success
    assert_includes response.body, '"component":"Crud/Resource"'
    assert_includes response.body, '"basePath":"/admin/permissions"'
    assert_includes response.body, '"editable":true'
  end

  test "updates editable field from list context" do
    permission = permissions(:one)

    patch permission_path(permission), params: {
      permission: {
        name: "用户查看权限"
      }
    }

    assert_redirected_to permissions_path
    assert_equal "用户查看权限", permission.reload.name
  end

  test "keeps key immutable when disabled_on_edit is configured" do
    permission = permissions(:one)

    patch permission_path(permission), params: {
      permission: {
        key: "users.create"
      }
    }

    assert_redirected_to permissions_path
    assert_equal "users.read", permission.reload.key
  end

  test "exports permissions as csv" do
    get export_permissions_path, params: { q: "Users Read" }

    assert_response :success
    assert_includes response.headers["Content-Type"], "text/csv"
    assert_includes response.body, "ID,名称,权限键,资源,动作,描述,创建时间"
    assert_includes response.body, "Users Read"
    refute_includes response.body, "Users Update"
  end

  private

  def login_as_admin
    post login_path, params: {
      session: {
        login: users(:one).email,
        password: "password123"
      }
    }

    assert_redirected_to admin_root_path
  end
end
