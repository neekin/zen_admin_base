require "test_helper"
require "rails/generators/test_case"
require Rails.root.join("lib/generators/admin/resource/resource_generator")
require Rails.root.join("lib/generators/api/resource/resource_generator")

class AdminResourceGeneratorTest < Rails::Generators::TestCase
  tests Admin::ResourceGenerator
  destination Rails.root.join("tmp/generators/admin_resource")

  setup :prepare_destination

  test "registers admin resource" do
    run_generator [
      "Product",
      "--label=商品",
      "--icon=ShoppingOutlined",
      "--path=products",
      "--priority=80"
    ]

    assert_file "app/admin/resources.rb" do |content|
      assert_includes content, "Admin::ResourceRegistry.register(\n  Product,"
      assert_includes content, 'path: "products"'
      assert_includes content, 'label: "商品"'
      assert_includes content, 'icon: "ShoppingOutlined"'
      assert_includes content, "priority: 80"
    end
  end

  test "skips duplicated admin resource" do
    run_generator [ "Product", "--label=商品" ]
    first_content = File.read(File.join(destination_root, "app/admin/resources.rb"))

    run_generator [ "Product", "--label=商品二次" ]

    assert_equal first_content, File.read(File.join(destination_root, "app/admin/resources.rb"))
  end
end

class ApiResourceGeneratorTest < Rails::Generators::TestCase
  tests Api::ResourceGenerator
  destination Rails.root.join("tmp/generators/api_resource")

  setup :prepare_destination

  test "registers api resource with dsl options" do
    run_generator [
      "Product",
      "--version=v1",
      "--path=products",
      "--name=商品",
      "--only=index", "show", "create", "update",
      "--permit=name", "sku", "price",
      "--search=name", "sku",
      "--filter=status", "enabled:boolean",
      "--sort=id", "created_at",
      "--default-sort=created_at:desc"
    ]

    assert_file "app/api/resources.rb" do |content|
      assert_includes content, "Api::ResourceRegistry.register(\n  Product,"
      assert_includes content, "version: :v1"
      assert_includes content, 'path: "products"'
      assert_includes content, 'name: "商品"'
      assert_includes content, "only: %i[index show create update]"
      assert_includes content, "permit: %i[name sku price]"
      assert_includes content, "search_fields: %i[name sku]"
      assert_includes content, "{ key: :enabled, type: :boolean }"
      assert_includes content, "default_sort: { key: :created_at, direction: :desc }"
    end
  end
end
