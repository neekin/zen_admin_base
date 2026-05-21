# 类似 Django admin.py：在这里注册 API 资源即可生成 /api/:version 下的 REST 接口
Api::ResourceRegistry.register(
  User,
  version: :v1,
  path: "users",
  name: "用户",
  description: "用户信息查询接口（支持搜索、过滤、排序、分页）",
  only: %i[index show],
  auth: :jwt,
  permit: %i[name username email active],
  scope: -> { User.active },
  search_fields: %i[name username email],
  filter_fields: [
    { key: :active, type: :boolean },
    { key: :created_at, type: :date_range }
  ],
  sort_fields: %i[id name username created_at],
  default_sort: { key: :name, direction: :asc },
  pagination: { default_per_page: 20, max_per_page: 100 },
  field_permissions: {
    email: { read: "users.read_email", write: "users.update_email" },
    active: { write: "users.update_active" }
  },
  serializer: {
    only: %i[id name username email active created_at]
  }
)

Api::ResourceRegistry.register(
  Tag,
  version: :v1,
  path: "tags",
  name: "标签",
  description: "标签 API 资源（用于演示 API DSL 的 CRUD、字段权限与审计）",
  only: %i[index show create update destroy],
  auth: :jwt,
  permit: %i[name key color description],
  search_fields: %i[name key description],
  filter_fields: [
    { key: :created_at, type: :date_range }
  ],
  sort_fields: %i[id name key created_at],
  default_sort: { key: :name, direction: :asc },
  pagination: { default_per_page: 20, max_per_page: 100 },
  field_permissions: {
    color: { write: "tags.update_color" }
  },
  serializer: {
    only: %i[id name key color description created_at updated_at]
  }
)
