require "test_helper"

class Api::ResourcesControllerTest < ActionDispatch::IntegrationTest
  test "health endpoint stays public" do
    get api_v1_health_path

    assert_response :success
    assert_equal "ok", JSON.parse(response.body).fetch("status")
  end

  test "registered api resource requires jwt" do
    get api_v1_users_path

    assert_response :unauthorized
    payload = JSON.parse(response.body)
    assert_equal "unauthorized", payload.fetch("error")
    assert payload.fetch("requestId").present?
    assert response.headers["X-RateLimit-Limit"].present?
    assert response.headers["X-RateLimit-Remaining"].present?
  end

  test "registered api resource returns serialized records with jwt" do
    get api_v1_users_path, headers: bearer_headers(users(:one))

    assert_response :success
    payload = JSON.parse(response.body)
    first_user = payload.fetch("data").find { |item| item.fetch("id") == users(:one).id }

    assert_equal users(:one).username, first_user.fetch("username")
    assert_equal true, first_user.fetch("active")
    refute first_user.key?("password_digest")
    assert payload.dig("meta", "pagination", "total").positive?
  end

  test "registered api resource hides fields without configured field permission" do
    grant_permission(users(:two), resource: "users", action: "read")

    get api_v1_users_path, headers: bearer_headers(users(:two))

    assert_response :success
    payload = JSON.parse(response.body)
    record = payload.fetch("data").find { |item| item.fetch("id") == users(:two).id }

    assert_equal users(:two).username, record.fetch("username")
    refute record.key?("email")
  end

  test "registered api resource show returns one record" do
    get api_v1_user_path(users(:one)), headers: bearer_headers(users(:one))

    assert_response :success
    payload = JSON.parse(response.body)
    assert_equal users(:one).email, payload.dig("data", "email")
  end

  test "missing api record returns unified not found error" do
    get api_v1_tag_path(999_999), headers: bearer_headers(users(:one))

    assert_response :not_found
    payload = JSON.parse(response.body)
    assert_equal "not_found", payload.fetch("error")
    assert_equal "not_found", payload.fetch("code")
    assert payload.fetch("requestId").present?
  end

  test "unknown api route returns unified not found error" do
    get "/api/v1/missing-resource"

    assert_response :not_found
    payload = JSON.parse(response.body)
    assert_equal "not_found", payload.fetch("error")
    assert payload.fetch("timestamp").present?
  end

  test "invalid jwt is rejected" do
    get api_v1_users_path, headers: { "Authorization" => "Bearer invalid.token.value" }

    assert_response :unauthorized
  end

  test "legacy api key can access registered api resource" do
    previous = ENV["ADMIN_API_KEY"]
    ENV["ADMIN_API_KEY"] = "test-api-key"

    get api_v1_users_path, headers: { "Authorization" => "Bearer test-api-key" }

    assert_response :success
    assert JSON.parse(response.body).fetch("data").any?
  ensure
    ENV["ADMIN_API_KEY"] = previous
  end

  test "registered api resource supports search and pagination params" do
    get api_v1_users_path, params: { q: "alice", per_page: 1, page: 1 }, headers: bearer_headers(users(:one))

    assert_response :success
    payload = JSON.parse(response.body)

    assert_equal 1, payload.fetch("data").size
    assert_equal users(:one).id, payload.dig("data", 0, "id")
    assert_equal 1, payload.dig("meta", "pagination", "perPage")
    assert_equal 1, payload.dig("meta", "pagination", "total")
    assert_equal "alice", payload.dig("meta", "query", "q")
  end

  test "registered api resource supports filters and sort fallback" do
    get api_v1_users_path, params: { filters: { active: false }, sort_by: "unknown" }, headers: bearer_headers(users(:one))

    assert_response :success
    payload = JSON.parse(response.body)

    assert_equal [], payload.fetch("data")
    assert_equal 0, payload.dig("meta", "pagination", "total")
    assert_equal "name", payload.dig("meta", "pagination", "sortBy")
    assert_equal "asc", payload.dig("meta", "pagination", "sortDirection")
  end

  test "field write permissions drop protected attrs before update" do
    grant_permission(users(:two), resource: "tags", action: "update")

    patch api_v1_tag_path(tags(:one)), params: {
      tag: {
        description: "已调整描述",
        color: "#db0011"
      }
    }, headers: bearer_headers(users(:two))

    assert_response :success
    tags(:one).reload
    assert_equal "已调整描述", tags(:one).description
    assert_equal "#0094FF", tags(:one).color
    assert_not_equal "#DB0011", tags(:one).color
  end

  test "missing required resource parameter returns unified bad request error" do
    patch api_v1_tag_path(tags(:one)), params: {}, headers: bearer_headers(users(:one))

    assert_response :bad_request
    payload = JSON.parse(response.body)
    assert_equal "bad_request", payload.fetch("error")
    assert_equal "tag", payload.dig("details", "param")
    assert payload.fetch("requestId").present?
  end

  test "validation failure returns unified details" do
    post api_v1_tags_path, params: {
      tag: {
        name: "",
        key: "",
        color: "blue"
      }
    }, headers: bearer_headers(users(:one))

    assert_response :unprocessable_entity
    payload = JSON.parse(response.body)
    assert_equal "validation_failed", payload.fetch("error")
    assert payload.dig("details", "messages").any?
  end

  test "api create operation writes audit log with sanitized request payload" do
    assert_difference -> { AdminAuditLog.where(action: "api.create").count }, 1 do
      post api_v1_tags_path, params: {
        tag: {
          name: "审计标签",
          key: "audit_tag",
          color: "#0094ff",
          description: "通过 API 创建"
        }
      }, headers: bearer_headers(users(:one))
    end

    assert_response :created
    log = AdminAuditLog.where(action: "api.create").recent.first
    assert_equal "api", log.metadata.fetch("source")
    assert_equal "tags", log.metadata.fetch("apiResource")
    assert_equal "audit_tag", log.metadata.dig("requestPayload", "key")
    assert_equal "审计标签", log.audited_changes.fetch("name")
  end

  test "api update operation writes audit diff" do
    assert_difference -> { AdminAuditLog.where(action: "api.update").count }, 1 do
      patch api_v1_tag_path(tags(:two)), params: {
        tag: {
          description: "更新后的公开接口"
        }
      }, headers: bearer_headers(users(:one))
    end

    assert_response :success
    log = AdminAuditLog.where(action: "api.update").recent.first
    assert_equal "api", log.metadata.fetch("source")
    assert_equal "tags", log.metadata.fetch("apiResource")
    assert_equal [ "公开接口", "更新后的公开接口" ], log.audited_changes.fetch("description")
  end

  test "api resource hides soft deleted records" do
    tags(:one).update!(deleted_at: Time.current)

    get api_v1_tags_path, headers: bearer_headers(users(:one))

    assert_response :success
    ids = JSON.parse(response.body).fetch("data").map { |item| item.fetch("id") }
    refute_includes ids, tags(:one).id
  end

  private

  def bearer_headers(user)
    { "Authorization" => "Bearer #{JsonWebToken.encode(sub: user.id)}" }
  end

  def grant_permission(user, resource:, action:)
    permission = Permission.find_or_create_by!(resource: resource, action: action) do |item|
      item.key = "#{resource}.#{action}"
      item.name = "#{resource.humanize} #{action.humanize}"
      item.description = "测试权限 #{resource}.#{action}"
    end

    role = user.roles.first
    role.permissions << permission unless role.permissions.exists?(permission.id)
  end
end
