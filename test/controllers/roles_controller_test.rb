require "test_helper"

class RolesControllerTest < ActionDispatch::IntegrationTest
  setup do
    login_as_admin
  end

  test "renders generic crud page for roles with inline relation field" do
    get roles_path
    assert_response :success
    assert_includes response.body, '"component":"Crud/Resource"'
    assert_includes response.body, '"basePath":"/admin/roles"'
    assert_includes response.body, '"key":"permission_ids"'
    assert_includes response.body, '"type":"permission_matrix"'
    assert_includes response.body, '"permissionMatrix"'
    assert_includes response.body, '"actions":["read","create","update","destroy"'
    assert_includes response.body, '"editable":true'
  end

  test "creates role with inline permission ids" do
    post roles_path, params: {
      role: {
        name: "运营管理员",
        key: "ops_admin",
        description: "可维护接口与角色",
        permission_ids: [ permissions(:one).id, permissions(:two).id ]
      }
    }

    assert_redirected_to roles_path

    role = Role.find_by!(key: "ops_admin")
    assert_equal [ permissions(:one).id, permissions(:two).id ].sort, role.permission_ids.sort
  end

  test "keeps key immutable when disabled_on_edit is configured" do
    role = roles(:two)

    patch role_path(role), params: {
      role: {
        name: "观察员-改名",
        key: "changed_key",
        description: "更新描述",
        permission_ids: [ permissions(:two).id ]
      }
    }

    assert_redirected_to roles_path

    role.reload
    assert_equal "readonly", role.key
    assert_equal "观察员-改名", role.name
  end

  test "updates list editable field name with partial payload" do
    role = roles(:two)

    patch role_path(role), params: {
      role: {
        name: "只读观察员"
      }
    }

    assert_redirected_to roles_path
    assert_equal "只读观察员", role.reload.name
  end

  test "exports roles as csv" do
    get export_roles_path, params: { q: "超级管理员" }

    assert_response :success
    assert_includes response.headers["Content-Type"], "text/csv"
    assert_includes response.body, "ID,名称,标识,描述,创建时间"
    assert_includes response.body, "超级管理员"
    refute_includes response.body, "观察员"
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
