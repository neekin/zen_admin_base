class ApiEndpoint < ApplicationRecord
  include AdminCrudConfigurable

  HTTP_METHODS = %w[GET POST PUT PATCH DELETE].freeze

  before_validation :normalize_endpoint

  validates :name, :path, :http_method, presence: true
  validates :http_method, inclusion: { in: HTTP_METHODS }
  validates :path, format: { with: %r{\A/} }
  validates :path, uniqueness: { scope: :http_method }

  scope :enabled, -> { where(enabled: true) }

  configure_admin_crud(
    page: {
      title: "API 配置",
      subtitle: "所有 API 控制器约定放在 app/controllers/api 目录下。"
    },
    messages: {
      create: "API 配置已创建",
      update: "API 配置已更新",
      destroy: "API 配置已删除"
    },
    search: {
      fields: %i[name path description],
      placeholder: "搜索 API 名称、路径、描述"
    },
    pagination: {
      default_per_page: 20,
      per_page_options: [ 10, 20, 50, 100 ],
      max_per_page: 200
    },
    audit: {
      enabled: true,
      limit: 80
    },
    bulk_actions: [
      {
        key: :enable,
        label: "批量启用",
        kind: :update,
        changes: { enabled: true },
        success_message: "批量启用完成"
      },
      {
        key: :disable,
        label: "批量停用",
        kind: :update,
        changes: { enabled: false },
        success_message: "批量停用完成"
      },
      {
        key: :destroy,
        label: "批量删除",
        kind: :destroy,
        success_message: "批量删除完成"
      }
    ],
    export: {
      enabled: true,
      filename: "api_endpoints.csv",
      columns: [
        { key: :id, label: "ID" },
        { key: :name, label: "名称" },
        { key: :path, label: "路径" },
        { key: :http_method, label: "HTTP 方法" },
        { key: :enabled, label: "启用" },
        { key: :description, label: "描述" },
        { key: :created_at, label: "创建时间" }
      ]
    },
    filter_fields: [
      {
        key: :http_method,
        label: "HTTP 方法",
        type: :select,
        options: HTTP_METHODS
      },
      {
        key: :created_at,
        label: "创建时间",
        type: :date_range
      },
      {
        key: :enabled,
        label: "状态",
        type: :select,
        options: [
          { label: "启用", value: true },
          { label: "停用", value: false }
        ]
      }
    ],
    sort_fields: [
      { key: :path, label: "路径" },
      { key: :http_method, label: "HTTP 方法" },
      { key: :name, label: "名称" },
      { key: :created_at, label: "创建时间" }
    ],
    default_sort: { key: :path, direction: :asc },
    table: {
      list_editable: [ :enabled ],
      columns: [
        { key: :name, label: "名称" },
        { key: :path, label: "路径" },
        { key: :http_method, label: "HTTP 方法", width: 120 },
        { key: :enabled, label: "状态", width: 100, editable: true },
        { key: :description, label: "描述" },
        { key: :created_at, label: "创建时间", width: 190 }
      ]
    },
    form: {
      fields: [
        {
          key: :name,
          label: "名称",
          required: true,
          placeholder: "用户列表接口",
          help_text: "建议命名为业务对象 + 动作，例如 用户列表、订单详情。"
        },
        {
          key: :path,
          label: "路径",
          required: true,
          placeholder: "/api/v1/users",
          prepopulate_from: %i[name],
          prepopulate_separator: "-",
          help_text: "支持根据名称自动预填，可手动调整。必须以 / 开头。"
        },
        {
          key: :http_method,
          label: "HTTP 方法",
          type: :select,
          required: true,
          options: HTTP_METHODS,
          help_text: "生产环境建议使用最小授权原则。"
        },
        { key: :enabled, label: "启用", type: :boolean, required: false, help_text: "停用后该接口在管理列表中保留记录。" },
        { key: :description, label: "描述", type: :textarea, required: false, help_text: "可记录鉴权、限流、调用方等说明。" }
      ]
    },
    permit_fields: %i[name path http_method description enabled]
  )

  private

  def normalize_endpoint
    self.http_method = http_method.to_s.strip.upcase
    self.path = "/#{path}" if path.present? && !path.start_with?("/")
  end
end
