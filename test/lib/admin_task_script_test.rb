require "test_helper"
require "fileutils"
require "rake"
require "tmpdir"
require "stringio"

extend Rake::DSL

unless defined?(AdminTaskScript) && AdminTaskScript.respond_to?(:register_admin_resource!)
  load Rails.root.join("lib/tasks/admin.rake")
end

class AdminTaskScriptTest < ActiveSupport::TestCase
  test "register_admin_resource! appends resource registration" do
    with_registration_file(<<~RUBY) do |path|
      Admin::ResourceRegistry.register(
        Role,
        label: "角色",
        icon: "SafetyCertificateOutlined",
        priority: 30
      )
    RUBY
      result = AdminTaskScript.register_admin_resource!(
        model_name: "Tag",
        label: "标签管理",
        icon: "TagsOutlined",
        registration_file: path,
        stdout: StringIO.new
      )

      content = File.read(path)
      assert_equal :created, result.fetch(:status)
      assert_includes content, "Admin::ResourceRegistry.register(\n  Tag,"
      assert_includes content, 'label: "标签管理"'
      assert_includes content, 'icon: "TagsOutlined"'
      assert_includes content, "priority: 40"
    end
  end

  test "permission_specs includes resources from registry" do
    with_registration_file(<<~RUBY) do |path|
      Admin::ResourceRegistry.register(
        UserNotification,
        label: "通知",
        icon: "BellOutlined",
        priority: 90
      )
    RUBY
      specs = AdminTaskScript.permission_specs(registration_file: path)

      assert_equal AdminTaskScript::DEFAULT_PERMISSION_ACTIONS, specs[:user_notifications]
    end
  end

  test "register_admin_resource! creates permissions and syncs builtin roles" do
    with_registration_file("") do |path|
      assert_difference -> { Permission.where(resource: "user_notifications").count }, 4 do
        AdminTaskScript.register_admin_resource!(
          model_name: "UserNotification",
          label: "通知",
          icon: "BellOutlined",
          registration_file: path,
          stdout: StringIO.new
        )
      end

      read_permission = Permission.find_by!(resource: "user_notifications", action: "read")
      create_permission = Permission.find_by!(resource: "user_notifications", action: "create")

      assert_includes roles(:one).permissions.reload, create_permission
      assert_includes roles(:two).permissions.reload, read_permission
      refute_includes roles(:two).permissions.reload, create_permission
    end
  end

  test "register_admin_resource! skips duplicated model registration" do
    with_registration_file(<<~RUBY) do |path|
      Admin::ResourceRegistry.register(
        Tag,
        label: "标签",
        icon: "TagsOutlined",
        priority: 50
      )
    RUBY
      original = File.read(path)

      result = AdminTaskScript.register_admin_resource!(
        model_name: "Tag",
        label: "标签管理",
        icon: "AppstoreOutlined",
        registration_file: path,
        stdout: StringIO.new
      )

      assert_equal :exists, result.fetch(:status)
      assert_equal original, File.read(path)
    end
  end

  test "resolve_resource_registration_inputs parses priority and navigation" do
    resolved = AdminTaskScript.resolve_resource_registration_inputs(
      args: { model: "Tag", label: "标签", priority: "80", navigation: "false" },
      env: {}
    )

    assert_equal "Tag", resolved.fetch(:model_name)
    assert_equal "标签", resolved.fetch(:label)
    assert_equal 80, resolved.fetch(:priority)
    assert_equal false, resolved.fetch(:navigation)
  end

  test "register_admin_resource! raises for unknown model" do
    with_registration_file("") do |path|
      assert_raises(ArgumentError) do
        AdminTaskScript.register_admin_resource!(
          model_name: "MissingModel",
          registration_file: path,
          stdout: StringIO.new
        )
      end
    end
  end

  private

  def with_registration_file(body)
    dir = Dir.mktmpdir("admin-resource-registry")
    path = File.join(dir, "resources.rb")
    content = body.to_s.strip
    if content.empty?
      File.write(path, "")
    else
      File.write(path, "#{AdminTaskScript::RESOURCE_REGISTRATION_HEADER}\n\n#{content}\n")
    end

    yield(path)
  ensure
    Admin::ResourceRegistry.load_default!
    FileUtils.rm_rf(dir) if dir
  end
end
