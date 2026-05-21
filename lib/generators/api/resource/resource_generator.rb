require "rails/generators"

module Api
  class ResourceGenerator < Rails::Generators::NamedBase
    HEADER = "# 类似 Django admin.py：在这里注册 API 资源即可生成 /api/:version 下的 REST 接口".freeze
    DEFAULT_ACTIONS = %w[index show].freeze
    ALL_ACTIONS = %w[index show create update destroy].freeze

    desc "Register a model in app/api/resources.rb so REST endpoints are generated from the API DSL."

    class_option :version, type: :string, default: "v1", desc: "API 版本，例如 v1"
    class_option :path, type: :string, desc: "API 路径片段，例如 products"
    class_option :name, type: :string, desc: "OpenAPI 文档中的资源名称"
    class_option :description, type: :string, desc: "OpenAPI 文档中的资源说明"
    class_option :only, type: :array, default: DEFAULT_ACTIONS, desc: "开放动作：index show create update destroy"
    class_option :auth, type: :string, default: "jwt", desc: "认证方式：jwt / none"
    class_option :policy, type: :boolean, default: true, desc: "是否启用 Pundit 授权"
    class_option :permit, type: :array, default: [], desc: "create/update 白名单字段"
    class_option :search, type: :array, default: [], desc: "关键词搜索字段"
    class_option :filter, type: :array, default: [], desc: "过滤字段，可写 status 或 active:boolean"
    class_option :sort, type: :array, default: [], desc: "排序字段"
    class_option :default_sort, type: :string, desc: "默认排序，例如 created_at:desc"
    class_option :default_per_page, type: :numeric, default: 20, desc: "默认分页条数"
    class_option :max_per_page, type: :numeric, default: 100, desc: "最大分页条数"
    class_option :serializer, type: :array, default: [], desc: "响应字段；不传时使用 id + permit + created_at/updated_at"
    class_option :audit, type: :boolean, default: true, desc: "是否记录 API 审计日志"

    def register_resource
      ensure_registration_file!

      if resource_registered?
        say_status :skip, "#{class_name} #{resolved_version} 已在 #{registration_path} 注册"
        return
      end

      append_to_file registration_path, "\n\n#{registration_block}\n"
      say_status :insert, "#{class_name} -> #{registration_path}"
      say_status :hint, "需要写接口时，建议显式传 --permit 与 --only index show create update destroy"
    end

    private

    def registration_path
      "app/api/resources.rb"
    end

    def registration_file
      File.join(destination_root, registration_path)
    end

    def ensure_registration_file!
      return if File.exist?(registration_file)

      create_file registration_path, "#{HEADER}\n"
    end

    def resource_registered?
      return false unless File.exist?(registration_file)

      content = File.read(registration_file)
      content.match?(
        /Api::ResourceRegistry\.register\(\s*#{Regexp.escape(class_name)}\b.*?version:\s*(?::#{Regexp.escape(resolved_version)}|["']#{Regexp.escape(resolved_version)}["'])/m
      )
    end

    def registration_block
      lines = [
        "Api::ResourceRegistry.register(",
        "  #{class_name},"
      ]

      registration_options.each_with_index do |option, index|
        suffix = index == registration_options.size - 1 ? "" : ","
        lines << "  #{option}#{suffix}"
      end

      lines << ")"
      lines.join("\n")
    end

    def registration_options
      [
        "version: :#{resolved_version}",
        %(path: #{resolved_path.inspect}),
        %(name: #{resolved_name.inspect}),
        %(description: #{resolved_description.inspect}),
        "only: #{symbol_array_literal(resolved_actions)}",
        "auth: #{auth_literal}",
        "policy: #{policy_enabled?}",
        "permit: #{symbol_array_literal(option_list(:permit))}",
        "search_fields: #{symbol_array_literal(option_list(:search))}",
        "filter_fields: #{filter_fields_literal}",
        "sort_fields: #{symbol_array_literal(resolved_sort_fields)}",
        "default_sort: #{default_sort_literal}",
        "pagination: { default_per_page: #{resolved_default_per_page}, max_per_page: #{resolved_max_per_page} }",
        "audit: #{audit_enabled?}",
        "serializer: { only: #{symbol_array_literal(resolved_serializer_fields)} }"
      ]
    end

    def resolved_version
      options[:version].to_s.delete_prefix(":").presence || "v1"
    end

    def resolved_path
      options[:path].presence || class_name.demodulize.underscore.pluralize.dasherize
    end

    def resolved_name
      options[:name].presence || class_name.demodulize.underscore.humanize
    end

    def resolved_description
      options[:description].presence || "#{resolved_name} API 资源"
    end

    def resolved_actions
      option_list(:only).select { |action| ALL_ACTIONS.include?(action) }.presence || DEFAULT_ACTIONS
    end

    def resolved_sort_fields
      option_list(:sort).presence || %w[id created_at updated_at]
    end

    def resolved_serializer_fields
      option_list(:serializer).presence || (%w[id] + option_list(:permit) + %w[created_at updated_at]).uniq
    end

    def auth_literal
      value = options[:auth].to_s
      return "false" if %w[false none public].include?(value)

      ":#{value.presence || "jwt"}"
    end

    def policy_enabled?
      ActiveModel::Type::Boolean.new.cast(options[:policy])
    end

    def audit_enabled?
      ActiveModel::Type::Boolean.new.cast(options[:audit])
    end

    def resolved_default_per_page
      [ options[:default_per_page].to_i, 1 ].max
    end

    def resolved_max_per_page
      [ options[:max_per_page].to_i, resolved_default_per_page ].max
    end

    def default_sort_literal
      key, direction = options[:default_sort].to_s.split(":", 2)
      key = resolved_sort_fields.first if key.blank?
      direction = direction.to_s.downcase
      direction = "asc" unless %w[asc desc].include?(direction)

      "{ key: :#{key}, direction: :#{direction} }"
    end

    def filter_fields_literal
      filters = Array(options[:filter]).map(&:to_s).reject(&:blank?)
      return "[]" if filters.empty?

      lines = filters.map do |item|
        key, type = item.split(":", 2)
        key = normalize_identifier(key)
        type = normalize_identifier(type.presence || "select")
        next if key.blank?

        "    { key: :#{key}, type: :#{type} }"
      end.compact

      "[\n#{lines.join(",\n")}\n  ]"
    end

    def symbol_array_literal(values)
      normalized = Array(values).map(&:to_s).reject(&:blank?)
      normalized.empty? ? "%i[]" : "%i[#{normalized.join(" ")}]"
    end

    def option_list(key)
      Array(options[key]).map { |item| normalize_identifier(item) }.reject(&:blank?)
    end

    def normalize_identifier(value)
      value.to_s.strip.delete_prefix(":").underscore.gsub(/[^a-z0-9_]/, "_").gsub(/_+/, "_").gsub(/\A_+|_+\z/, "")
    end
  end
end
