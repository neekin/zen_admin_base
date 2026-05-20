class Permission < ApplicationRecord
  include AdminCrudConfigurable

  has_many :role_permissions, dependent: :destroy
  has_many :roles, through: :role_permissions

  before_validation :normalize_fields
  before_validation :derive_key

  validates :name, :key, :resource, :action, presence: true
  validates :key, uniqueness: true, format: { with: /\A[a-z][a-z0-9_]*\.[a-z][a-z0-9_]*\z/ }
  validates :resource, :action, format: { with: /\A[a-z][a-z0-9_]*\z/ }
  validates :action, uniqueness: { scope: :resource }

  configure_admin_crud(
    page: {
      title: "权限管理",
      subtitle: "维护 resource.action 权限定义，供角色和 Pundit 授权使用。"
    },
    messages: {
      create: "权限已创建",
      update: "权限已更新",
      destroy: "权限已删除"
    },
    search: {
      fields: %i[name key resource action description],
      placeholder: "搜索名称、权限键、资源、动作"
    },
    sort_fields: [
      { key: :resource, label: "资源" },
      { key: :action, label: "动作" },
      { key: :key, label: "权限键" },
      { key: :created_at, label: "创建时间" }
    ],
    default_sort: { key: :resource, direction: :asc },
    filter_fields: [
      { key: :resource, label: "资源", type: :select },
      { key: :action, label: "动作", type: :select },
      { key: :created_at, label: "创建时间", type: :date_range }
    ],
    table: {
      list_editable: [ :name ],
      columns: [
        { key: :name, label: "名称", editable: true },
        { key: :key, label: "权限键", width: 240 },
        { key: :resource, label: "资源", width: 140 },
        { key: :action, label: "动作", width: 120 },
        { key: :description, label: "描述" },
        { key: :created_at, label: "创建时间", width: 190 }
      ]
    },
    form: {
      fields: [
        { key: :name, label: "名称", required: true, placeholder: "例如：用户查看权限" },
        { key: :resource, label: "资源", required: true, placeholder: "例如：users" },
        { key: :action, label: "动作", required: true, placeholder: "例如：read" },
        {
          key: :key,
          label: "权限键",
          placeholder: "例如：users.read",
          prepopulate_from: %i[resource action],
          prepopulate_separator: ".",
          disabled_on_edit: true,
          help_text: "创建后保持稳定，避免影响策略判断。留空会按 resource.action 自动生成。"
        },
        { key: :description, label: "描述", type: :textarea, required: false }
      ]
    },
    permit_fields: %i[name key resource action description],
    bulk_actions: [
      { key: :destroy, label: "批量删除", kind: :destroy }
    ],
    export: {
      enabled: true,
      filename: "permissions.csv",
      columns: [
        { key: :id, label: "ID" },
        { key: :name, label: "名称" },
        { key: :key, label: "权限键" },
        { key: :resource, label: "资源" },
        { key: :action, label: "动作" },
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

  def normalize_fields
    self.resource = resource.to_s.strip.downcase.tr("-", "_")
    self.action = action.to_s.strip.downcase.tr("-", "_")
    self.key = key.to_s.strip.downcase.tr("-", "_")
  end

  def derive_key
    self.key = "#{resource}.#{action}" if key.blank? && resource.present? && action.present?
  end
end
