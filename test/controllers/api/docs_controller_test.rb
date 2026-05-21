require "test_helper"

class Api::DocsControllerTest < ActionDispatch::IntegrationTest
  test "redirects swagger page to login when unauthenticated" do
    get api_docs_path
    assert_redirected_to login_path
  end

  test "redirects openapi document to login when unauthenticated" do
    get api_docs_openapi_path
    assert_redirected_to login_path
  end

  test "returns openapi json document for authenticated user" do
    login_as_admin
    get api_docs_openapi_path

    assert_response :success
    payload = JSON.parse(response.body)

    assert_equal "3.1.0", payload.fetch("openapi")
    assert payload.dig("paths", "/api/v1/auth/login", "post").present?
    assert payload.dig("paths", "/api/v1/auth/refresh", "post").present?
    assert payload.dig("paths", "/api/v1/auth/logout", "delete").present?
    assert payload.dig("paths", "/api/v1/users", "get").present?
    assert payload.dig("paths", "/api/v1/tags", "post").present?
    assert_equal "tags.update_color", payload.dig("paths", "/api/v1/tags/{id}", "patch", "x-fieldPermissions", "color", "write")
  end

  test "returns swagger ui page with preauthorized jwt for authenticated user" do
    login_as_admin
    get api_docs_path

    assert_response :success
    assert_includes response.body, "SwaggerUIBundle"
    assert_includes response.body, api_docs_openapi_url(host: "www.example.com")
    assert_includes response.body, "API 调试凭证（自动生成）"
    assert_includes response.body, "preauthorizeApiKey(\"bearerAuth\""
    assert_includes response.body, "copy-docs-jwt"
  end

  test "hides api docs in production by default" do
    login_as_admin
    previous_force_production = Rails.application.config.x.api_docs_force_production
    previous = ENV["ENABLE_API_DOCS"]
    Rails.application.config.x.api_docs_force_production = true
    ENV.delete("ENABLE_API_DOCS")

    get api_docs_path
    assert_response :not_found
  ensure
    Rails.application.config.x.api_docs_force_production = previous_force_production
    ENV["ENABLE_API_DOCS"] = previous
  end

  test "allows api docs in production when ENABLE_API_DOCS is true" do
    login_as_admin
    previous_force_production = Rails.application.config.x.api_docs_force_production
    previous = ENV["ENABLE_API_DOCS"]
    Rails.application.config.x.api_docs_force_production = true
    ENV["ENABLE_API_DOCS"] = "true"

    get api_docs_path
    assert_response :success
    assert_includes response.body, "SwaggerUIBundle"
  ensure
    Rails.application.config.x.api_docs_force_production = previous_force_production
    ENV["ENABLE_API_DOCS"] = previous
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
