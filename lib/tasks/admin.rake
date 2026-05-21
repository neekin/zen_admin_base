require "io/console"
require "fileutils"

module AdminTaskScript
  DEFAULT_PERMISSION_ACTIONS = %i[read create update destroy].freeze
  BASE_PERMISSION_SPECS = {
    users: DEFAULT_PERMISSION_ACTIONS,
    roles: DEFAULT_PERMISSION_ACTIONS,
    permissions: DEFAULT_PERMISSION_ACTIONS,
    tags: DEFAULT_PERMISSION_ACTIONS,
    api_endpoints: DEFAULT_PERMISSION_ACTIONS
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
      description: "拥有用户、角色、权限、标签和 API 配置管理权限。",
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
      enabled: true,
      tags: %w[public monitoring]
    },
    {
      name: "用户列表",
      path: "/api/v1/users",
      http_method: "GET",
      description: "示例 API 控制器，返回启用用户列表。",
      enabled: true,
      tags: %w[core internal]
    }
  ].freeze

  TAG_SPECS = [
    { key: "core", name: "核心", color: "#0094ff", description: "核心业务接口" },
    { key: "public", name: "公开", color: "#52c41a", description: "可公开访问或公开文档接口" },
    { key: "internal", name: "内部", color: "#fa8c16", description: "仅内部系统调用接口" },
    { key: "monitoring", name: "监控", color: "#722ed1", description: "监控、巡检、健康检查接口" }
  ].freeze
  RESOURCE_REGISTRATION_HEADER = "# 类似 Django admin.py：在这里注册模型即可自动生成后台 CRUD 路由和入口".freeze
  DEFAULT_RESOURCE_ICON = "AppstoreOutlined".freeze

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

  def resolve_resource_registration_inputs(args:, env: ENV)
    model_name = args[:model].presence || env["ADMIN_RESOURCE_MODEL"].presence
    raise ArgumentError, "缺少模型名，请通过 model 参数或 ADMIN_RESOURCE_MODEL 提供。" if model_name.blank?

    priority_value = args[:priority].presence || env["ADMIN_RESOURCE_PRIORITY"].presence
    navigation_value = args[:navigation].presence || env["ADMIN_RESOURCE_NAVIGATION"].presence

    {
      model_name: model_name,
      label: args[:label].presence || env["ADMIN_RESOURCE_LABEL"].presence,
      icon: args[:icon].presence || env["ADMIN_RESOURCE_ICON"].presence,
      path: args[:path].presence || env["ADMIN_RESOURCE_PATH"].presence,
      priority: parse_resource_priority(priority_value),
      navigation: navigation_value.blank? ? true : cast_bool(navigation_value)
    }
  end

  def register_admin_resource!(model_name:, label: nil, icon: nil, path: nil, priority: nil, navigation: true,
    registration_file: Rails.root.join("app/admin/resources.rb"), stdout: $stdout)
    model = resolve_model(model_name)
    raise ArgumentError, "模型不存在：#{model_name}" if model.nil?
    raise ArgumentError, "模型必须继承 ApplicationRecord：#{model_name}" unless model <= ApplicationRecord
    raise ArgumentError, "抽象模型不能注册：#{model_name}" if model.abstract_class?

    Admin::ResourceRegistry.load_default!(registration_file: registration_file)

    route_key = model.model_name.route_key
    existing = Admin::ResourceRegistry.fetch(route_key)
    if existing
      stdout.puts("资源已注册：#{model.name} -> /admin/#{existing.path}（跳过写入）")
      ensure_resource_permissions_if_available!(resource_key: route_key, stdout: stdout)
      return { status: :exists, model: model, entry: existing }
    end

    resolved_label = label.to_s.strip.presence || model.model_name.human(count: 2)
    resolved_icon = icon.to_s.strip.presence || DEFAULT_RESOURCE_ICON
    resolved_path = path.to_s.strip.presence
    resolved_route_path = resolved_path || route_key.dasherize
    resolved_priority = priority || next_resource_priority
    resolved_navigation = cast_bool(navigation)
    conflicted = Admin::ResourceRegistry.all.find { |item| item.path == resolved_route_path }
    raise ArgumentError, "路径已被 #{conflicted.model.name} 占用：#{resolved_route_path}" if conflicted

    block = build_resource_registration_block(
      model_name: model.name,
      label: resolved_label,
      icon: resolved_icon,
      path: resolved_path,
      priority: resolved_priority,
      navigation: resolved_navigation
    )
    append_resource_registration_block!(block: block, registration_file: registration_file)

    Admin::ResourceRegistry.load_default!(registration_file: registration_file)
    created = Admin::ResourceRegistry.fetch(route_key)
    stdout.puts("已注册后台资源：#{model.name} -> /admin/#{created.path}")
    ensure_resource_permissions_if_available!(resource_key: route_key, stdout: stdout)

    { status: :created, model: model, entry: created }
  end

  def permission_specs(registration_file: Rails.root.join("app/admin/resources.rb"))
    Admin::ResourceRegistry.load_default!(registration_file: registration_file)
    registered_specs = Admin::ResourceRegistry.all.to_h do |entry|
      [ entry.route_key.to_sym, DEFAULT_PERMISSION_ACTIONS ]
    end

    BASE_PERMISSION_SPECS.merge(registered_specs)
  rescue StandardError
    BASE_PERMISSION_SPECS
  end

  def ensure_permissions!(permission_specs: self.permission_specs, stdout: $stdout)
    created = 0
    updated = 0
    permissions = []

    permission_specs.each do |resource, actions|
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

  def ensure_resource_permissions_if_available!(resource_key:, stdout: $stdout)
    return [] unless table_available?("Permission")

    permissions = ensure_permissions!(
      permission_specs: { resource_key.to_sym => DEFAULT_PERMISSION_ACTIONS },
      stdout: stdout
    )
    sync_builtin_roles_for_permissions!(permissions: permissions, stdout: stdout)
    permissions
  end

  def sync_builtin_roles_for_permissions!(permissions:, stdout: $stdout)
    return unless table_available?("Role")

    roles = Role.where(key: ROLE_SPECS.map { |role| role.fetch(:key) }).index_by(&:key)
    return if roles.empty?

    ROLE_SPECS.each do |role_spec|
      role = roles[role_spec.fetch(:key)]
      next unless role

      allowed_actions = role_spec[:allowed_actions]
      role_permissions = allowed_actions.nil? ? permissions : permissions.select { |permission| allowed_actions.include?(permission.action) }
      next if role_permissions.empty?

      role.permission_ids = (role.permission_ids + role_permissions.map(&:id)).uniq
    end

    stdout.puts("已同步内置角色权限。")
  end

  def table_available?(model_name)
    model = model_name.safe_constantize
    model&.table_exists?
  rescue StandardError
    false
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

  def ensure_tags!(stdout: $stdout)
    created = 0
    updated = 0
    tags = []

    TAG_SPECS.each do |tag_spec|
      tag = Tag.find_or_initialize_by(key: tag_spec.fetch(:key))
      is_new_record = tag.new_record?

      tag.name = tag_spec.fetch(:name)
      tag.color = tag_spec.fetch(:color)
      tag.description = tag_spec.fetch(:description)

      changed = tag.changed?
      tag.save! if is_new_record || changed

      created += 1 if is_new_record
      updated += 1 if !is_new_record && changed
      tags << tag
    end

    stdout.puts("标签初始化完成：总计 #{TAG_SPECS.size}，新增 #{created}，更新 #{updated}")
    tags
  end

  def ensure_api_endpoints!(tags_by_key: {}, stdout: $stdout)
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

      tag_ids = Array(endpoint_spec[:tags]).filter_map { |key| tags_by_key[key]&.id }
      endpoint.tag_ids = tag_ids if tag_ids.any?
    end

    stdout.puts("API 配置初始化完成：总计 #{API_ENDPOINT_SPECS.size}，新增 #{created}，更新 #{updated}")
  end

  def ensure_initial_data!(stdout: $stdout)
    permissions = ensure_permissions!(stdout: stdout)
    ensure_roles!(permissions: permissions, stdout: stdout)
    tags = ensure_tags!(stdout: stdout)
    ensure_api_endpoints!(tags_by_key: tags.index_by(&:key), stdout: stdout)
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

  def parse_resource_priority(value)
    return nil if value.blank?

    Integer(value, 10)
  rescue ArgumentError, TypeError
    raise ArgumentError, "priority 必须是整数，当前值：#{value.inspect}"
  end

  def next_resource_priority
    ((Admin::ResourceRegistry.all.map(&:priority).max || 0) + 10).to_i
  end

  def resolve_model(model_name)
    return model_name if model_name.is_a?(Class)

    model_name.to_s.safe_constantize
  end

  def build_resource_registration_block(model_name:, label:, icon:, path:, priority:, navigation:)
    options = []
    options << %(path: #{path.inspect}) if path.present?
    options << %(label: #{label.inspect})
    options << %(icon: #{icon.inspect})
    options << %(priority: #{priority})
    options << "navigation: false" unless navigation

    lines = [
      "Admin::ResourceRegistry.register(",
      "  #{model_name},"
    ]
    options.each_with_index do |option, index|
      suffix = index == options.size - 1 ? "" : ","
      lines << "  #{option}#{suffix}"
    end
    lines << ")"
    lines.join("\n")
  end

  def append_resource_registration_block!(block:, registration_file:)
    FileUtils.mkdir_p(File.dirname(registration_file.to_s))

    content = File.exist?(registration_file) ? File.read(registration_file) : ""
    next_content =
      if content.strip.empty?
        "#{RESOURCE_REGISTRATION_HEADER}\n#{block}\n"
      else
        "#{content.rstrip}\n\n#{block}\n"
      end

    File.write(registration_file, next_content)
  end
end

namespace :admin do
  desc "显示后台初始化命令帮助"
  task :help do
    puts <<~HELP
      可用命令（类似 Django manage 命令）：

      1) bin/rails admin:init_data
         仅初始化角色/权限/标签/API 配置，不创建管理员。

      2) bin/rails "admin:create_super_admin[email,password,name,username]"
         创建或更新超级管理员。
         也支持环境变量：ADMIN_EMAIL / ADMIN_PASSWORD / ADMIN_NAME / ADMIN_USERNAME
         不传邮箱时会交互式提示输入。

      3) bin/rails "admin:bootstrap[email,password,name,username]"
         一次性执行初始化数据 + 创建管理员（推荐首次部署使用）。

      4) bin/rails "admin:register[model,label,icon,path,priority,navigation]"
         向 app/admin/resources.rb 追加资源注册，自动生成后台入口与 CRUD 路由。
         同步创建 read/create/update/destroy 权限，并追加到内置角色。
         例子：bin/rails "admin:register[Product,商品,AppstoreOutlined]"

      常用环境变量：
      - ADMIN_EMAIL=admin@example.com
      - ADMIN_PASSWORD='StrongPassword123!'
      - ADMIN_NAME='Admin'
      - ADMIN_USERNAME='admin'
      - ADMIN_NON_INTERACTIVE=true         # 禁止交互输入，缺字段时报错退出
      - ADMIN_UPDATE_PASSWORD=true         # 对已存在管理员强制重置密码
      - ADMIN_RESOURCE_MODEL=Product        # admin:register 模型名（必填）
      - ADMIN_RESOURCE_LABEL='商品'
      - ADMIN_RESOURCE_ICON='AppstoreOutlined'
      - ADMIN_RESOURCE_PATH='products'
      - ADMIN_RESOURCE_PRIORITY=80
      - ADMIN_RESOURCE_NAVIGATION=true

      示例：
      - ADMIN_EMAIL=admin@example.com ADMIN_PASSWORD='StrongPassword123!' bin/rails admin:bootstrap
      - ADMIN_EMAIL=admin@example.com ADMIN_PASSWORD='NewPassword123!' ADMIN_UPDATE_PASSWORD=true bin/rails admin:create_super_admin
      - bin/rails "admin:create_super_admin[admin@example.com,StrongPassword123!,Admin,admin]"
      - bin/rails "admin:register[Product,商品,AppstoreOutlined]"
      - ADMIN_RESOURCE_MODEL=Product ADMIN_RESOURCE_LABEL='商品' bin/rails admin:register
    HELP
  end

  desc "初始化角色、权限、标签、API 配置（幂等）"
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

  desc "注册后台资源（写入 app/admin/resources.rb，幂等）"
  task :register, %i[model label icon path priority navigation] => :environment do |_task, args|
    resolved = AdminTaskScript.resolve_resource_registration_inputs(args: args)

    puts("开始注册后台资源...")
    result = AdminTaskScript.register_admin_resource!(
      model_name: resolved.fetch(:model_name),
      label: resolved.fetch(:label),
      icon: resolved.fetch(:icon),
      path: resolved.fetch(:path),
      priority: resolved.fetch(:priority),
      navigation: resolved.fetch(:navigation)
    )
    puts(result.fetch(:status) == :created ? "完成。" : "已存在，无需变更。")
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
