permission_specs = {
  users: %i[read create update destroy],
  roles: %i[read create update destroy],
  permissions: %i[read create update destroy],
  api_endpoints: %i[read create update destroy]
}

permissions = permission_specs.flat_map do |resource, actions|
  actions.map do |action|
    Permission.find_or_create_by!(resource: resource.to_s, action: action.to_s) do |permission|
      permission.name = "#{resource.to_s.humanize} #{action.to_s.humanize}"
      permission.key = "#{resource}.#{action}"
      permission.description = "允许执行 #{resource}.#{action}"
    end
  end
end

super_admin = Role.find_or_create_by!(key: "super_admin") do |role|
  role.name = "超级管理员"
  role.description = "拥有所有后台权限，适合系统初始化账号。"
end
super_admin.permissions = permissions

admin = Role.find_or_create_by!(key: "admin") do |role|
  role.name = "管理员"
  role.description = "拥有用户、角色、权限和 API 配置管理权限。"
end
admin.permissions = permissions

readonly = Role.find_or_create_by!(key: "readonly") do |role|
  role.name = "只读观察员"
  role.description = "只能查看后台数据，不能新增、修改或删除。"
end
readonly.permissions = permissions.select { |permission| permission.action == "read" }

if ENV["ADMIN_EMAIL"].present? && ENV["ADMIN_PASSWORD"].present?
  raw_username = ENV.fetch("ADMIN_USERNAME", ENV.fetch("ADMIN_EMAIL").split("@").first)
  sanitized_username = raw_username.to_s.strip.downcase.gsub(/[^a-z0-9_.-]/, "_").gsub(/_+/, "_")
  sanitized_username = sanitized_username.gsub(/\A[._-]+|[._-]+\z/, "")
  sanitized_username = "admin" if sanitized_username.blank?
  sanitized_username = sanitized_username[0, 32]
  sanitized_username = "#{sanitized_username}0" while sanitized_username.length < 3

  root_user = User.find_or_initialize_by(email: ENV.fetch("ADMIN_EMAIL"))
  root_user.name = ENV.fetch("ADMIN_NAME", "Admin")
  root_user.username = sanitized_username
  root_user.active = true
  root_user.password = ENV.fetch("ADMIN_PASSWORD")
  root_user.password_confirmation = ENV.fetch("ADMIN_PASSWORD")
  root_user.save!
  root_user.roles = [ super_admin ]
  root_user.auth_identities.find_or_create_by!(provider: "password") do |identity|
    identity.uid = "user-#{root_user.id}"
    identity.meta = { login_methods: %w[username email] }
    identity.linked_at = Time.current
  end
end

[
  [ "健康检查", "/api/v1/health", "GET", "公开健康检查接口，用于部署和监控。" ],
  [ "用户列表", "/api/v1/users", "GET", "示例 API 控制器，返回启用用户列表。" ]
].each do |name, path, method, description|
  ApiEndpoint.find_or_create_by!(path: path, http_method: method) do |endpoint|
    endpoint.name = name
    endpoint.description = description
    endpoint.enabled = true
  end
end
