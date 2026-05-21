require "test_helper"

class TagsControllerTest < ActionDispatch::IntegrationTest
  setup do
    login_as_admin
  end

  test "renders generic crud page for tags" do
    get tags_path
    assert_response :success
    assert_includes response.body, '"component":"Crud/Resource"'
    assert_includes response.body, '"basePath":"/admin/tags"'
    assert_includes response.body, '"editable":true'
    assert_includes response.body, '"recycleBin":{"enabled":true'
    assert_includes response.body, '"layout":{"type":"sections"'
    assert_includes response.body, '"import":{"enabled":true'
  end

  test "supports django style admin aliases" do
    previous_settings = Tag.admin_crud_settings.deep_dup

    Tag.admin_crud_settings = {}
    Tag.configure_django_admin(
      list_display: %i[name key color],
      list_editable: %i[color],
      search_fields: %i[name key],
      list_filter: [ :created_at ],
      ordering: [ "-created_at" ],
      list_per_page: 10,
      readonly_fields: %i[key],
      fields: %i[name key color description],
      fieldsets: [
        [ "基础信息", { fields: %i[name key color], columns: 2 } ],
        [ "说明", { fields: %i[description], columns: 1 } ]
      ],
      prepopulated_fields: {
        key: { fields: %i[name], separator: "_" }
      }
    )

    get tags_path

    assert_response :success
    assert_includes response.body, '"columns":[{"key":"name"'
    assert_includes response.body, '"key":"created_at","label":"Created at","type":"date_range"'
    assert_includes response.body, '"sortBy":"created_at","sortDirection":"desc"'
    assert_includes response.body, '"perPage":10'
    assert_includes response.body, '"readOnly":true'
    assert_includes response.body, '"prepopulateFrom":["name"]'
    assert_includes response.body, '"prepopulateSeparator":"_"'
    assert_includes response.body, '"title":"基础信息"'
  ensure
    Tag.admin_crud_settings = previous_settings if previous_settings
  end

  test "creates a tag record" do
    post tags_path, params: {
      tag: {
        name: "内部",
        key: "internal",
        color: "#FA8C16",
        description: "内部调用接口"
      }
    }

    assert_redirected_to tags_path

    tag = Tag.find_by!(key: "internal")
    assert_equal "内部", tag.name
    assert_equal "#FA8C16", tag.color
  end

  test "exports tags as csv" do
    get export_tags_path, params: { q: "核心" }

    assert_response :success
    assert_includes response.headers["Content-Type"], "text/csv"
    assert_includes response.body, "ID,名称,标识,颜色,描述,创建时间"
    assert_includes response.body, "核心"
    refute_includes response.body, "公开"
  end

  test "imports tags from csv" do
    file = Tempfile.new([ "tags", ".csv" ])
    file.write("名称,标识,颜色,描述\n导入标签,imported_tag,#0094ff,通过 CSV 导入\n")
    file.rewind

    assert_difference "Tag.count", 1 do
      post import_tags_path, params: {
        file: Rack::Test::UploadedFile.new(file.path, "text/csv")
      }
    end

    assert_redirected_to tags_path
    tag = Tag.find_by!(key: "imported_tag")
    assert_equal "导入标签", tag.name
    assert_equal "#0094FF", tag.color
  ensure
    file&.close
    file&.unlink
  end

  test "soft deletes restores and purges a tag through recycle bin" do
    tag = tags(:one)

    delete tag_path(tag)
    assert_redirected_to tags_path
    assert tag.reload.deleted_at.present?

    get tags_path, params: { trash: 1 }
    assert_response :success
    assert_includes response.body, '"inTrash":true'
    assert_includes response.body, "删除时间"

    post restore_tag_path(tag)
    assert_redirected_to tags_path
    assert_nil tag.reload.deleted_at

    delete tag_path(tag)
    assert tag.reload.deleted_at.present?

    delete purge_tag_path(tag)
    assert_redirected_to tags_path
    assert_not Tag.exists?(tag.id)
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
