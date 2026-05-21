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
    assert_includes response.body, '"inlines":[{"key":"api_endpoint_tags_attributes"'
    assert_includes response.body, '"association":"api_endpoint_tags"'
    assert_includes response.body, '"key":"tag_id"'
    assert_includes response.body, '"remoteSearch":true'
    assert_includes response.body, '"path":"/admin/api-endpoints/relation-options/tag_id"'
    assert_includes response.body, '"key":"mark_internal"'
    assert_includes response.body, "核心"
    assert_includes response.body, '"recycleBin":{"enabled":true'
    assert_includes response.body, '"layout":{"type":"tabs"'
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

  test "creates api endpoint with inline tag ids" do
    post api_endpoints_path, params: {
      api_endpoint: {
        name: "订单详情",
        path: "/api/v1/orders/:id",
        http_method: "GET",
        description: "订单详情接口",
        enabled: true,
        tag_ids: [ tags(:one).id, tags(:two).id ]
      }
    }

    assert_redirected_to api_endpoints_path

    endpoint = ApiEndpoint.find_by!(path: "/api/v1/orders/:id", http_method: "GET")
    assert_equal [ tags(:one).id, tags(:two).id ].sort, endpoint.tag_ids.sort
  end

  test "creates api endpoint with inline formset records" do
    post api_endpoints_path, params: {
      api_endpoint: {
        name: "支付通知",
        path: "/api/v1/payments/callback",
        http_method: "POST",
        description: "支付回调接口",
        enabled: true,
        api_endpoint_tags_attributes: [
          { tag_id: tags(:one).id },
          { tag_id: tags(:two).id }
        ]
      }
    }

    assert_redirected_to api_endpoints_path

    endpoint = ApiEndpoint.find_by!(path: "/api/v1/payments/callback", http_method: "POST")
    assert_equal [ tags(:one).id, tags(:two).id ].sort, endpoint.tag_ids.sort
  end

  test "returns remote relation options for inline tag field" do
    get "/admin/api-endpoints/relation-options/tag_id", params: { q: "核" }

    assert_response :success
    options = JSON.parse(response.body).fetch("options")

    assert_includes options.map { |item| item.fetch("label") }, "核心"
    refute_includes options.map { |item| item.fetch("label") }, "公开"
  end

  test "updates api endpoint inline formset records and removes missing rows" do
    endpoint = api_endpoints(:two)
    existing_join = api_endpoint_tags(:two)

    patch api_endpoint_path(endpoint), params: {
      api_endpoint: {
        name: endpoint.name,
        path: endpoint.path,
        http_method: endpoint.http_method,
        description: endpoint.description,
        enabled: endpoint.enabled,
        api_endpoint_tags_attributes: [
          { id: existing_join.id, tag_id: tags(:one).id }
        ]
      }
    }

    assert_redirected_to api_endpoints_path
    assert_equal [ tags(:one).id ], endpoint.reload.tag_ids
  end

  test "exports filtered records as csv" do
    get export_api_endpoints_path, params: { q: "健康检查" }

    assert_response :success
    assert_includes response.headers["Content-Type"], "text/csv"
    assert_includes response.body, "ID,名称,路径,HTTP 方法,标签,启用,描述,创建时间"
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

  test "custom admin action marks selected api endpoints as internal and writes audit logs" do
    endpoint = api_endpoints(:one)

    post bulk_api_endpoints_path, params: {
      action_key: "mark_internal",
      ids: [ endpoint.id ]
    }

    assert_redirected_to api_endpoints_path
    assert endpoint.reload.tags.exists?(key: "internal")

    log = AdminAuditLog.where(action: "admin_action.mark_internal", auditable_type: "ApiEndpoint", auditable_id: endpoint.id).last
    assert_not_nil log
    assert_equal "mark_internal", log.metadata["adminAction"]
    assert log.metadata["snapshotBefore"].present?
    assert log.metadata["snapshotAfter"].present?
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
      assert created.reload.deleted_at.present?
    end

    assert_equal 1, AdminAuditLog.where(action: "create", auditable_type: "ApiEndpoint", auditable_id: endpoint_id).count
    assert_equal 1, AdminAuditLog.where(action: "update", auditable_type: "ApiEndpoint", auditable_id: endpoint_id).count
    assert_equal 1, AdminAuditLog.where(action: "destroy", auditable_type: "ApiEndpoint", auditable_id: endpoint_id).count
  end

  test "bulk restore and purge from recycle bin" do
    endpoint = api_endpoints(:one)
    delete api_endpoint_path(endpoint)
    assert endpoint.reload.deleted_at.present?

    post bulk_api_endpoints_path, params: {
      trash: 1,
      action_key: "restore",
      ids: [ endpoint.id ]
    }

    assert_redirected_to api_endpoints_path
    assert_nil endpoint.reload.deleted_at

    delete api_endpoint_path(endpoint)
    assert endpoint.reload.deleted_at.present?

    post bulk_api_endpoints_path, params: {
      trash: 1,
      action_key: "purge",
      ids: [ endpoint.id ]
    }

    assert_redirected_to api_endpoints_path
    assert_not ApiEndpoint.exists?(endpoint.id)
  end

  test "restores an api endpoint from audit history including inline formset" do
    endpoint = api_endpoints(:two)
    original_name = endpoint.name
    original_tag_ids = endpoint.tag_ids.sort
    existing_join = api_endpoint_tags(:two)

    patch api_endpoint_path(endpoint), params: {
      api_endpoint: {
        name: "用户列表-错误修改",
        path: endpoint.path,
        http_method: endpoint.http_method,
        description: endpoint.description,
        enabled: endpoint.enabled,
        api_endpoint_tags_attributes: [
          { id: existing_join.id, tag_id: tags(:one).id }
        ]
      }
    }
    assert_redirected_to api_endpoints_path

    endpoint.reload
    assert_equal "用户列表-错误修改", endpoint.name
    assert_equal [ tags(:one).id ], endpoint.tag_ids

    audit_log = AdminAuditLog.where(action: "update", auditable_type: "ApiEndpoint", auditable_id: endpoint.id).last
    post restore_audit_log_api_endpoints_path(audit_log)

    assert_redirected_to api_endpoints_path
    endpoint.reload
    assert_equal original_name, endpoint.name
    assert_equal original_tag_ids, endpoint.tag_ids.sort
    assert_equal 1, AdminAuditLog.where(action: "rollback", auditable_type: "ApiEndpoint", auditable_id: endpoint.id).count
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
