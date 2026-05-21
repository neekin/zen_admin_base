class Tag < ApplicationRecord
  include AdminCrudConfigurable

  has_many :api_endpoint_tags, dependent: :destroy
  has_many :api_endpoints, through: :api_endpoint_tags

  before_validation :normalize_key
  before_validation :normalize_color

  validates :name, :key, presence: true
  validates :key, uniqueness: true, format: { with: /\A[a-z][a-z0-9_]*\z/ }
  validates :color, format: { with: /\A#[0-9a-fA-F]{6}\z/ }

  configure_admin_crud(
    page: {
      title: "标签管理",
      subtitle: "维护可复用标签，并在 API 配置中通过 inline 关联。"
    },
    messages: {
      create: "标签已创建",
      update: "标签已更新",
      destroy: "标签已删除"
    },
    soft_delete: {
      enabled: true
    },
    search: {
      fields: %i[name key description color],
      placeholder: "搜索标签名称、标识或描述"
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
      list_editable: [ :name, :color ],
      columns: [
        { key: :name, label: "名称", editable: true },
        { key: :key, label: "标识", width: 180 },
        { key: :color, label: "颜色", width: 140, editable: true },
        { key: :description, label: "描述" },
        { key: :created_at, label: "创建时间", width: 190 }
      ]
    },
    form: {
      layout: {
        type: :sections,
        sections: [
          {
            key: :base,
            title: "基础信息",
            columns: 2,
            fields: %i[name key color]
          },
          {
            key: :content,
            title: "说明",
            columns: 1,
            fields: %i[description]
          }
        ]
      },
      fields: [
        { key: :name, label: "名称", required: true, placeholder: "例如：核心接口" },
        {
          key: :key,
          label: "标识",
          required: true,
          placeholder: "例如：core",
          disabled_on_edit: true,
          prepopulate_from: %i[name],
          prepopulate_separator: "_",
          help_text: "创建后不建议修改，避免影响已关联 API。"
        },
        { key: :color, label: "颜色", required: true, placeholder: "#0094ff", help_text: "必须是 6 位十六进制颜色值。" },
        { key: :description, label: "描述", type: :textarea, required: false, span: 1 }
      ]
    },
    permit_fields: %i[name key color description],
    bulk_actions: [
      { key: :destroy, label: "批量删除", kind: :destroy }
    ],
    import: {
      enabled: true,
      max_rows: 1_000,
      columns: [
        { key: :name, label: "名称" },
        { key: :key, label: "标识" },
        { key: :color, label: "颜色" },
        { key: :description, label: "描述" }
      ]
    },
    export: {
      enabled: true,
      filename: "tags.csv",
      columns: [
        { key: :id, label: "ID" },
        { key: :name, label: "名称" },
        { key: :key, label: "标识" },
        { key: :color, label: "颜色" },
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

  def normalize_color
    normalized = color.to_s.strip
    self.color = normalized.presence || "#0094ff"
    self.color = color.upcase
  end
end
