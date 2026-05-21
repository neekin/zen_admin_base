require "rails/generators"

module Admin
  class ResourceGenerator < Rails::Generators::NamedBase
    HEADER = "# 类似 Django admin.py：在这里注册模型即可自动生成后台 CRUD 路由和入口".freeze
    DEFAULT_ICON = "AppstoreOutlined".freeze

    desc "Register a model in app/admin/resources.rb so it appears in /admin automatically."

    class_option :label, type: :string, desc: "后台显示名称，例如 商品"
    class_option :icon, type: :string, default: DEFAULT_ICON, desc: "Ant Design icon 名称"
    class_option :path, type: :string, desc: "后台路径片段，例如 products"
    class_option :priority, type: :numeric, desc: "左侧导航排序权重"
    class_option :navigation, type: :boolean, default: true, desc: "是否显示在左侧导航"

    def register_resource
      ensure_registration_file!

      if resource_registered?
        say_status :skip, "#{class_name} 已在 #{registration_path} 注册"
        return
      end

      append_to_file registration_path, "\n\n#{registration_block}\n"
      say_status :insert, "#{class_name} -> #{registration_path}"
      say_status :hint, "执行 bin/rails admin:init_data 可同步 #{route_key} 的标准权限"
    end

    private

    def registration_path
      "app/admin/resources.rb"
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
      content.match?(/Admin::ResourceRegistry\.register\(\s*#{Regexp.escape(class_name)}\b/m)
    end

    def registration_block
      lines = [
        "Admin::ResourceRegistry.register(",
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
      options = []
      options << %(path: #{resolved_path.inspect}) if resolved_path.present?
      options << %(label: #{resolved_label.inspect})
      options << %(icon: #{resolved_icon.inspect})
      options << %(priority: #{resolved_priority})
      options << "navigation: false" unless navigation_enabled?
      options
    end

    def resolved_label
      options[:label].presence || class_name.demodulize.underscore.humanize
    end

    def resolved_icon
      options[:icon].presence || DEFAULT_ICON
    end

    def resolved_path
      options[:path].presence
    end

    def resolved_priority
      configured = options[:priority]
      return configured.to_i if configured.present?

      existing_priorities = File.exist?(registration_file) ? File.read(registration_file).scan(/priority:\s*(\d+)/).flatten.map(&:to_i) : []
      (existing_priorities.max || 0) + 10
    end

    def navigation_enabled?
      ActiveModel::Type::Boolean.new.cast(options[:navigation])
    end

    def route_key
      class_name.demodulize.underscore.pluralize
    end
  end
end
