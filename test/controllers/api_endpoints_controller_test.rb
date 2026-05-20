require "test_helper"

class ApiEndpointsControllerTest < ActionDispatch::IntegrationTest
  setup do
    login_as_admin
  end

  test "renders generic crud page for api endpoints" do
    get api_endpoints_path
    assert_response :success
    assert_includes response.body, '"component":"Crud/Resource"'
    assert_includes response.body, '"basePath":"/admin/api-endpoints"'
    assert_includes response.body, '"editable":true'
  end

  test "returns pagination, bulk and audit settings in page props" do
    18.times do |index|
      ApiEndpoint.create!(
        name: "批量接口#{index}",
        path: "/api/v1/paged_#{index}",
        http_method: "GET",
        description: "测试分页",
        enabled: true
      )
    end

    get api_endpoints_path, params: { page: 2, per_page: 10 }
    assert_response :success
    assert_includes response.body, '"pagination":{"page":2,"perPage":10'
    assert_includes response.body, '"bulk":{"enabled":true'
    assert_includes response.body, '"export":{"enabled":true'
    assert_includes response.body, '"audit":{"enabled":true'
    assert_includes response.body, '"type":"date_range"'
    assert_includes response.body, '"prepopulateFrom":["name"]'
    assert_includes response.body, '"helpText":"支持根据名称自动预填，可手动调整。必须以 / 开头。"'
  end

  test "supports date range filtering for created_at" do
    old_endpoint = ApiEndpoint.create!(
      name: "旧接口",
      path: "/api/v1/old",
      http_method: "GET",
      description: "旧接口",
      enabled: true
    )
    new_endpoint = ApiEndpoint.create!(
      name: "新接口",
      path: "/api/v1/new",
      http_method: "GET",
      description: "新接口",
      enabled: true
    )

    old_endpoint.update_columns(created_at: Time.zone.parse("2026-05-01 09:00:00"), updated_at: Time.zone.parse("2026-05-01 09:00:00"))
    new_endpoint.update_columns(created_at: Time.zone.parse("2026-05-18 09:00:00"), updated_at: Time.zone.parse("2026-05-18 09:00:00"))

    get api_endpoints_path, params: {
      filters: {
        created_at: [ "2026-05-10", "2026-05-20" ]
      }
    }

    assert_response :success
    assert_includes response.body, "新接口"
    refute_includes response.body, "旧接口"
  end

  test "updates list editable enabled field with partial payload" do
    endpoint = api_endpoints(:two)

    patch api_endpoint_path(endpoint), params: {
      api_endpoint: {
        enabled: true
      }
    }

    assert_redirected_to api_endpoints_path
    assert endpoint.reload.enabled?
  end

  test "exports filtered records as csv" do
    get export_api_endpoints_path, params: { q: "健康检查" }

    assert_response :success
    assert_includes response.headers["Content-Type"], "text/csv"
    assert_includes response.body, "ID,名称,路径,HTTP 方法,启用,描述,创建时间"
    assert_includes response.body, "健康检查"
    refute_includes response.body, "用户列表"
  end

  test "bulk disable updates records and writes audit logs" do
    endpoint_one = api_endpoints(:one)
    endpoint_two = api_endpoints(:two)

    post bulk_api_endpoints_path, params: {
      action_key: "disable",
      ids: [ endpoint_one.id, endpoint_two.id ]
    }

    assert_redirected_to api_endpoints_path

    endpoint_one.reload
    endpoint_two.reload

    assert_not endpoint_one.enabled?
    assert_not endpoint_two.enabled?

    logs = AdminAuditLog.where(action: "update", auditable_type: "ApiEndpoint", auditable_id: [ endpoint_one.id, endpoint_two.id ])
    assert_equal 2, logs.count
    assert logs.all? { |item| item.metadata["bulkAction"] == "disable" }
  end

  test "create update destroy all write audit logs" do
    endpoint_id = nil

    assert_difference "AdminAuditLog.count", 3 do
      post api_endpoints_path, params: {
        api_endpoint: {
          name: "订单列表",
          path: "/api/v1/orders",
          http_method: "GET",
          description: "订单接口",
          enabled: true
        }
      }
      assert_redirected_to api_endpoints_path

      created = ApiEndpoint.find_by!(path: "/api/v1/orders", http_method: "GET")
      endpoint_id = created.id

      patch api_endpoint_path(created), params: {
        api_endpoint: {
          name: "订单列表-更新",
          path: "/api/v1/orders",
          http_method: "GET",
          description: "订单接口更新",
          enabled: false
        }
      }
      assert_redirected_to api_endpoints_path

      delete api_endpoint_path(created)
      assert_redirected_to api_endpoints_path
    end

    assert_equal 1, AdminAuditLog.where(action: "create", auditable_type: "ApiEndpoint", auditable_id: endpoint_id).count
    assert_equal 1, AdminAuditLog.where(action: "update", auditable_type: "ApiEndpoint", auditable_id: endpoint_id).count
    assert_equal 1, AdminAuditLog.where(action: "destroy", auditable_type: "ApiEndpoint", auditable_id: endpoint_id).count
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
