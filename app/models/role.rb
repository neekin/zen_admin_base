class Role < ApplicationRecord
  include AdminCrudConfigurable

  has_many :user_roles, dependent: :destroy
  has_many :users, through: :user_roles
  has_many :role_permissions, dependent: :destroy
  has_many :permissions, through: :role_permissions

  before_validation :normalize_key

  validates :name, :key, presence: true
  validates :key, uniqueness: true, format: { with: /\A[a-z][a-z0-9_]*\z/ }

  configure_admin_crud(
    page: {
      title: "角色管理",
      subtitle: "支持角色基础信息维护与权限 inline 关联。"
    },
    messages: {
      create: "角色已创建",
      update: "角色已更新",
      destroy: "角色已删除"
    },
    search: {
      fields: %i[name key description],
      placeholder: "搜索角色名称、标识或描述"
    },
    sort_fields: [
      { key: :name, label: "名称" },
      { key: :key, label: "标识" },
      { key: :created_at, label: "创建时间" }
    ],
    default_sort: { key: :name, direction: :asc },
    filter_fields: [
      { key: :created_at, label: "创建时间", type: :date_range }
    ],
    table: {
      list_editable: [ :name ],
      columns: [
        { key: :name, label: "名称", editable: true },
        { key: :key, label: "标识", width: 180 },
        { key: :description, label: "描述" },
        { key: :created_at, label: "创建时间", width: 190 }
      ]
    },
    form: {
      layout: {
        type: :tabs,
        sections: [
          {
            key: :base,
            title: "基础信息",
            columns: 2,
            fields: %i[name key description]
          },
          {
            key: :permissions,
            title: "权限矩阵",
            columns: 1,
            fields: %i[permission_ids]
          }
        ]
      },
      fields: [
        { key: :name, label: "名称", required: true, placeholder: "例如：运营管理员", help_text: "用于后台展示，可中文。" },
        {
          key: :key,
          label: "标识",
          required: true,
          placeholder: "例如：ops_admin",
          disabled_on_edit: true,
          help_text: "角色标识创建后不建议修改，避免影响权限代码引用。"
        },
        { key: :description, label: "描述", type: :textarea, required: false },
        {
          key: :permission_ids,
          label: "权限矩阵",
          type: :permission_matrix,
          multiple: true,
          relation: {
            model: "Permission",
            label_method: :key,
            value_method: :id,
            order: :key
          },
          required: false
        }
      ]
    },
    permit_fields: [ :name, :key, :description, { permission_ids: [] } ],
    bulk_actions: [
      { key: :destroy, label: "批量删除", kind: :destroy }
    ],
    export: {
      enabled: true,
      filename: "roles.csv",
      columns: [
        { key: :id, label: "ID" },
        { key: :name, label: "名称" },
        { key: :key, label: "标识" },
        { key: :description, label: "描述" },
        { key: :created_at, label: "创建时间" }
      ]
    },
    audit: {
      enabled: true,
      limit: 80
    }
  )

  private

  def normalize_key
    self.key = key.to_s.strip.downcase.tr("-", "_")
  end
end
