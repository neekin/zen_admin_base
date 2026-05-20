require "io/console"

module AdminTaskScript
  PERMISSION_SPECS = {
    users: %i[read create update destroy],
    roles: %i[read create update destroy],
    permissions: %i[read create update destroy],
    api_endpoints: %i[read create update destroy]
  }.freeze

  ROLE_SPECS = [
    {
      key: "super_admin",
      name: "超级管理员",
      description: "拥有所有后台权限，适合系统初始化账号。",
      allowed_actions: nil
    },
    {
      key: "admin",
      name: "管理员",
      description: "拥有用户、角色、权限和 API 配置管理权限。",
      allowed_actions: nil
    },
    {
      key: "readonly",
      name: "只读观察员",
      description: "只能查看后台数据，不能新增、修改或删除。",
      allowed_actions: %w[read]
    }
  ].freeze

  API_ENDPOINT_SPECS = [
    {
      name: "健康检查",
      path: "/api/v1/health",
      http_method: "GET",
      description: "公开健康检查接口，用于部署和监控。",
      enabled: true
    },
    {
      name: "用户列表",
      path: "/api/v1/users",
      http_method: "GET",
      description: "示例 API 控制器，返回启用用户列表。",
      enabled: true
    }
  ].freeze

  module_function

  def cast_bool(value)
    ActiveModel::Type::Boolean.new.cast(value)
  end

  def sanitize_username(value)
    candidate = value.to_s.strip.downcase
    candidate = candidate.gsub(/[^a-z0-9_.-]/, "_").gsub(/_+/, "_")
    candidate = candidate.gsub(/\A[._-]+|[._-]+\z/, "")
    candidate = "admin" if candidate.blank?
    candidate = candidate[0, 32]
    candidate = "#{candidate}0" while candidate.length < 3
    candidate
  end

  def prompt(label:, default: nil, secret: false, allow_blank: false, stdin: $stdin, stdout: $stdout)
    loop do
      prompt_text = +"#{label}"
      prompt_text << " [#{default}]" if default.present?
      prompt_text << ": "

      stdout.print(prompt_text)
      stdout.flush

      input =
        if secret && stdin.respond_to?(:noecho) && stdin.tty?
          stdin.noecho(&:gets).to_s
        else
          stdin.gets.to_s
        end

      stdout.puts if secret

      value = input.strip
      value = default.to_s if value.blank? && default.present?
      return value if allow_blank || value.present?

      stdout.puts("输入不能为空，请重试。")
    end
  end

  def ensure_permissions!(stdout: $stdout)
    created = 0
    updated = 0
    permissions = []

    PERMISSION_SPECS.each do |resource, actions|
      actions.each do |action|
        permission = Permission.find_or_initialize_by(resource: resource.to_s, action: action.to_s)
        is_new_record = permission.new_record?

        permission.name = "#{resource.to_s.humanize} #{action.to_s.humanize}"
        permission.key = "#{resource}.#{action}"
        permission.description = "允许执行 #{resource}.#{action}"

        changed = permission.changed?
        permission.save! if is_new_record || changed

        created += 1 if is_new_record
        updated += 1 if !is_new_record && changed
        permissions << permission
      end
    end

    stdout.puts("权限初始化完成：总计 #{permissions.size}，新增 #{created}，更新 #{updated}")
    permissions
  end

  def ensure_roles!(permissions:, stdout: $stdout)
    created = 0
    updated = 0

    ROLE_SPECS.each do |role_spec|
      role = Role.find_or_initialize_by(key: role_spec.fetch(:key))
      is_new_record = role.new_record?

      role.name = role_spec.fetch(:name)
      role.description = role_spec.fetch(:description)
      changed = role.changed?

      role.save! if is_new_record || changed
      created += 1 if is_new_record
      updated += 1 if !is_new_record && changed

      allowed_actions = role_spec[:allowed_actions]
      role_permissions = allowed_actions.nil? ? permissions : permissions.select { |permission| allowed_actions.include?(permission.action) }
      role.permission_ids = role_permissions.map(&:id)
    end

    stdout.puts("角色初始化完成：总计 #{ROLE_SPECS.size}，新增 #{created}，更新 #{updated}")
  end

  def ensure_api_endpoints!(stdout: $stdout)
    created = 0
    updated = 0

    API_ENDPOINT_SPECS.each do |endpoint_spec|
      endpoint = ApiEndpoint.find_or_initialize_by(
        path: endpoint_spec.fetch(:path),
        http_method: endpoint_spec.fetch(:http_method)
      )
      is_new_record = endpoint.new_record?

      endpoint.name = endpoint_spec.fetch(:name)
      endpoint.description = endpoint_spec.fetch(:description)
      endpoint.enabled = endpoint_spec.fetch(:enabled)

      changed = endpoint.changed?
      endpoint.save! if is_new_record || changed

      created += 1 if is_new_record
      updated += 1 if !is_new_record && changed
    end

    stdout.puts("API 配置初始化完成：总计 #{API_ENDPOINT_SPECS.size}，新增 #{created}，更新 #{updated}")
  end

  def ensure_initial_data!(stdout: $stdout)
    permissions = ensure_permissions!(stdout: stdout)
    ensure_roles!(permissions: permissions, stdout: stdout)
    ensure_api_endpoints!(stdout: stdout)
  end

  def ensure_super_admin!(email:, username:, password:, name:, set_password: true, stdout: $stdout)
    role = Role.find_by!(key: "super_admin")

    user = User.find_or_initialize_by(email: email)
    if user.new_record?
      conflicted_user = User.find_by(username: username)
      raise ArgumentError, "用户名已被其他账号占用：#{username}" if conflicted_user
    end
    is_new_record = user.new_record?

    user.email = email
    user.username = username
    user.name = name
    user.active = true

    if set_password
      user.password = password
      user.password_confirmation = password
    elsif is_new_record
      raise ArgumentError, "新建管理员必须提供密码。"
    end

    user.save!
    user.role_ids = [ role.id ]
    user.auth_identities.find_or_create_by!(provider: "password") do |identity|
      identity.uid = "user-#{user.id}"
      identity.meta = { login_methods: %w[username email] }
      identity.linked_at = Time.current
    end

    action = is_new_record ? "创建" : "更新"
    stdout.puts("#{action}超级管理员成功：#{user.email} / #{user.username}（角色：super_admin）")
    user
  end

  def resolve_admin_inputs(args:, env: ENV, stdin: $stdin, stdout: $stdout)
    non_interactive = cast_bool(args[:non_interactive]) || cast_bool(env["ADMIN_NON_INTERACTIVE"])

    email = args[:email].presence || env["ADMIN_EMAIL"].presence
    username = args[:username].presence || env["ADMIN_USERNAME"].presence
    name = args[:name].presence || env["ADMIN_NAME"].presence || "Admin"
    password = args[:password].presence || env["ADMIN_PASSWORD"].presence
    update_password = cast_bool(args[:update_password].presence || env["ADMIN_UPDATE_PASSWORD"])
    update_password = true if password.present?

    unless non_interactive
      email = prompt(label: "管理员邮箱", default: email, stdin: stdin, stdout: stdout) if email.blank?
      username_default = username.presence || email.to_s.split("@").first
      username = prompt(label: "管理员用户名", default: username_default, stdin: stdin, stdout: stdout) if username.blank?
      name = prompt(label: "管理员姓名", default: name, stdin: stdin, stdout: stdout) if name.blank?

      if password.blank?
        password = prompt(label: "管理员密码（输入时不回显）", secret: true, allow_blank: true, stdin: stdin, stdout: stdout)
        update_password = password.present?
      end
    end

    username = sanitize_username(username.presence || email.to_s.split("@").first)

    raise ArgumentError, "缺少管理员邮箱，请通过参数或 ADMIN_EMAIL 提供。" if email.blank?
    raise ArgumentError, "缺少管理员用户名，请通过参数或 ADMIN_USERNAME 提供。" if username.blank?
    raise ArgumentError, "缺少管理员姓名，请通过参数或 ADMIN_NAME 提供。" if name.blank?

    if update_password && password.blank?
      raise ArgumentError, "需要更新密码时，必须提供 ADMIN_PASSWORD 或 password 参数。"
    end

    { email: email, username: username, name: name, password: password, update_password: update_password }
  end
end

namespace :admin do
  desc "显示后台初始化命令帮助"
  task :help do
    puts <<~HELP
      可用命令（类似 Django manage 命令）：

      1) bin/rails admin:init_data
         仅初始化角色/权限/API 配置，不创建管理员。

      2) bin/rails "admin:create_super_admin[email,password,name,username]"
         创建或更新超级管理员。
         也支持环境变量：ADMIN_EMAIL / ADMIN_PASSWORD / ADMIN_NAME / ADMIN_USERNAME
         不传邮箱时会交互式提示输入。

      3) bin/rails "admin:bootstrap[email,password,name,username]"
         一次性执行初始化数据 + 创建管理员（推荐首次部署使用）。

      常用环境变量：
      - ADMIN_EMAIL=admin@example.com
      - ADMIN_PASSWORD='StrongPassword123!'
      - ADMIN_NAME='Admin'
      - ADMIN_USERNAME='admin'
      - ADMIN_NON_INTERACTIVE=true         # 禁止交互输入，缺字段时报错退出
      - ADMIN_UPDATE_PASSWORD=true         # 对已存在管理员强制重置密码

      示例：
      - ADMIN_EMAIL=admin@example.com ADMIN_PASSWORD='StrongPassword123!' bin/rails admin:bootstrap
      - ADMIN_EMAIL=admin@example.com ADMIN_PASSWORD='NewPassword123!' ADMIN_UPDATE_PASSWORD=true bin/rails admin:create_super_admin
      - bin/rails "admin:create_super_admin[admin@example.com,StrongPassword123!,Admin,admin]"
    HELP
  end

  desc "初始化角色、权限、API 配置（幂等）"
  task init_data: :environment do
    puts("开始初始化后台基础数据...")
    AdminTaskScript.ensure_initial_data!
    puts("完成。")
  end

  desc "创建或更新超级管理员（可交互，幂等）"
  task :create_super_admin, %i[email password name username] => :environment do |_task, args|
    resolved = AdminTaskScript.resolve_admin_inputs(args: args)

    puts("开始创建或更新超级管理员...")
    AdminTaskScript.ensure_initial_data!
    AdminTaskScript.ensure_super_admin!(
      email: resolved.fetch(:email),
      username: resolved.fetch(:username),
      name: resolved.fetch(:name),
      password: resolved.fetch(:password),
      set_password: resolved.fetch(:update_password)
    )
    puts("完成。")
  rescue ArgumentError => e
    warn("参数错误：#{e.message}")
    exit(1)
  end

  desc "初始化基础数据并创建超级管理员（推荐首次部署使用）"
  task :bootstrap, %i[email password name username] => :environment do |_task, args|
    resolved = AdminTaskScript.resolve_admin_inputs(args: args)

    puts("开始执行 bootstrap...")
    AdminTaskScript.ensure_initial_data!
    AdminTaskScript.ensure_super_admin!(
      email: resolved.fetch(:email),
      username: resolved.fetch(:username),
      name: resolved.fetch(:name),
      password: resolved.fetch(:password),
      set_password: resolved.fetch(:update_password)
    )
    puts("bootstrap 完成。")
  rescue ArgumentError => e
    warn("参数错误：#{e.message}")
    exit(1)
  end
end
