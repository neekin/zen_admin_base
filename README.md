# Zen Admin Base

Rails + Inertia + React + Ant Design 的后台管理底座，默认主色为 `#0094ff`（并支持 `blue/orange/red` 品牌主题切换）。认证使用 Rails 原生 session + `has_secure_password`（支持用户名或邮箱登录），授权使用 Pundit，不依赖 Devise，并内置 Action Cable 实时通知能力。

## 技术栈

- Rails 8.1、SQLite、Puma
- Inertia Rails、React、TypeScript、Vite
- Ant Design、@ant-design/icons
- Pundit、bcrypt

## 主题配色

- 主题配置入口：`app/frontend/theme/antdTheme.ts`
- 当前支持：`blue`（传智蓝）、`orange`（富卫橙）、`red`（汇丰红）
- 后台右上角可直接切换主题，选择会持久化到浏览器本地存储。

## 启动

```sh
bundle install
yarn install
bin/rails db:migrate
ADMIN_EMAIL=you@example.com ADMIN_USERNAME=admin ADMIN_PASSWORD='your-strong-password' bin/rails admin:bootstrap
bin/dev
```

默认访问地址是 `http://localhost:3000`，如果环境中已有 `PORT` 会按该端口启动。Vite dev server 默认在 `http://localhost:3036`。  
当前路由约定：
- 公开入口：`/`（预留宣传页/商城/CMS 等业务入口）
- 后台入口：`/admin`
- 后台登录：`/admin/login`

## 管理命令（类似 Django）

后台初始化逻辑集中在一个脚本里：`lib/tasks/admin.rake`。  
你可以把它当成 Rails 版 `manage.py` 使用。

### 1) 查看帮助

```sh
bin/rails admin:help
```

### 2) 初始化基础数据（不创建管理员）

```sh
bin/rails admin:init_data
```

会初始化这些内容（幂等）：
- 权限：`users/roles/permissions/api_endpoints` 的 `read/create/update/destroy`
- 角色：`super_admin`、`admin`、`readonly`
- API 配置：`/api/v1/health`、`/api/v1/users`

### 3) 创建或更新超级管理员

方式 A：环境变量（推荐，适合 CI/部署）

```sh
ADMIN_EMAIL=admin@example.com ADMIN_USERNAME=admin ADMIN_PASSWORD='StrongPassword123!' ADMIN_NAME='Admin' bin/rails admin:create_super_admin
```

方式 B：参数（更像命令行参数）

```sh
bin/rails "admin:create_super_admin[admin@example.com,StrongPassword123!,Admin,admin]"
```

方式 C：交互式（不传邮箱时会提示输入）

```sh
bin/rails admin:create_super_admin
```

### 4) 一键初始化 + 创建管理员（首次部署推荐）

```sh
ADMIN_EMAIL=admin@example.com ADMIN_USERNAME=admin ADMIN_PASSWORD='StrongPassword123!' bin/rails admin:bootstrap
```

等价于先执行 `admin:init_data` 再执行 `admin:create_super_admin`。

### 5) 常用环境变量说明

- `ADMIN_EMAIL`：管理员邮箱
- `ADMIN_USERNAME`：管理员用户名（不传时默认取邮箱前缀）
- `ADMIN_PASSWORD`：管理员密码
- `ADMIN_NAME`：管理员显示名，默认 `Admin`
- `ADMIN_NON_INTERACTIVE=true`：禁止交互输入，缺字段直接报错退出
- `ADMIN_UPDATE_PASSWORD=true`：即使管理员已存在，也强制更新密码

说明：
- 如果管理员已存在且没有设置 `ADMIN_UPDATE_PASSWORD`，命令会保留原密码，只更新姓名/状态/角色。
- 所有命令都设计为幂等，可重复执行。

### 6) 与 `db:seed` 的关系

项目仍保留 `db/seeds.rb`，但推荐优先用 `admin:*` 命令做管理员与基础数据初始化，流程更清晰，也更接近 Django 管理命令的使用方式。

## 目录约定

- 后台页面控制器：`app/controllers/*_controller.rb`
- API 控制器：`app/controllers/api/**`
- React 页面：`app/frontend/pages/**`
- 后台布局：`app/frontend/components/AdminLayout.tsx`
- 左侧导航配置：`app/frontend/config/adminNavigation.tsx`
- 左侧导航组件：`app/frontend/components/AdminSidebar.tsx`
- Pundit 策略：`app/policies/**`

路径约定：
- 后台管理页面统一挂载在 `/admin/**`
- API 目录固定为 `app/controllers/api/**`（例如 `/api/v1/...`）

左侧导航支持两种方式：
- 配置项：直接维护 `defaultAdminNavigation`
- 可配置组件：`<AdminLayout title="..." navigationItems={customItems}>...</AdminLayout>`

## 通用 CRUD 模板（Django Admin 风格）

项目已内置通用 CRUD 底座：

- 后端通用控制器能力：`app/controllers/concerns/admin_crud_resource.rb`
- 模型可配置能力：`app/models/concerns/admin_crud_configurable.rb`
- 前端通用页面：`app/frontend/pages/Crud/Resource.tsx`

当前通用页已支持：
- 分页：页码、每页条数、总数、切换每页条数
- 批量操作：可配置批量更新/批量删除
- 审计日志：记录 create/update/destroy（含批量）并可在页面查看
- 列表快速编辑：支持 `list_editable`（类似 Django `list_editable`）
- 关联 inline：表单可直接配置 `*_ids` 多选关联（类似 Django admin inline 关联编辑）
- 导出：按当前搜索/过滤/排序导出 CSV
- 只读字段：支持 `read_only`、`read_only_on_create`、`disabled_on_edit`
- 字段提示：支持 `help_text`
- 预填字段：支持 `prepopulate_from`（类似 Django `prepopulated_fields`）
- 日期区间过滤：`filter_fields` 支持 `type: :date_range`

你可以在 scaffold 后快速接入，不再手写每个资源的 `Index.tsx` 列表/弹窗页面。

### 1) scaffold 生成资源

```sh
bin/rails g scaffold Product name:string sku:string status:string enabled:boolean stock:integer
bin/rails db:migrate
```

### 2) controller 指定使用通用 CRUD 页面

```ruby
# app/controllers/products_controller.rb
class ProductsController < ApplicationController
  include AdminCrudResource

  admin_crud_for Product
end
```

说明：scaffold 生成的 `index/show/new/edit` 这些默认 action 可以删掉，保留上面的最简 controller。

### 3) model 配置搜索/过滤/排序/表单（推荐）

```ruby
# app/models/product.rb
class Product < ApplicationRecord
  include AdminCrudConfigurable

  configure_admin_crud(
    page: {
      title: "商品管理",
      subtitle: "支持搜索、过滤、排序和弹窗编辑。"
    },
    search: {
      fields: %i[name sku],
      placeholder: "搜索名称或 SKU"
    },
    filter_fields: [
      { key: :status, label: "状态", type: :select, options: %w[draft published archived] },
      { key: :enabled, label: "启用状态", type: :select, options: [{ label: "启用", value: true }, { label: "停用", value: false }] }
    ],
    sort_fields: [
      { key: :name, label: "名称" },
      { key: :stock, label: "库存" },
      { key: :created_at, label: "创建时间" }
    ],
    default_sort: { key: :created_at, direction: :desc },
    pagination: {
      default_per_page: 20,
      per_page_options: [10, 20, 50, 100],
      max_per_page: 200
    },
    bulk_actions: [
      { key: :enable, label: "批量启用", kind: :update, changes: { enabled: true } },
      { key: :disable, label: "批量停用", kind: :update, changes: { enabled: false } },
      { key: :destroy, label: "批量删除", kind: :destroy }
    ],
    export: {
      enabled: true,
      filename: "products.csv",
      columns: [
        { key: :id, label: "ID" },
        { key: :name, label: "名称" },
        { key: :status, label: "状态" },
        { key: :created_at, label: "创建时间" }
      ]
    },
    audit: {
      enabled: true,
      limit: 80
    },
    permit_fields: %i[name sku status enabled stock]
  )
end
```

### 3.1) 关联 inline 配置示例（`*_ids`）

```ruby
form: {
  fields: [
    { key: :name, label: "角色名", required: true },
    {
      key: :permission_ids,
      label: "关联权限",
      type: :inline,
      multiple: true,
      relation: {
        model: "Permission",
        label_method: :key,
        value_method: :id,
        order: :key
      }
    }
  ]
},
permit_fields: [:name, { permission_ids: [] }]
```

说明：
- `type: :inline` + `multiple: true` 会渲染为多选关联控件
- `relation.model` 可写字符串或常量
- 如果字段名是 `*_ids`，系统也会自动按关联字段处理数组参数

### 3.2) Django 风格字段增强示例

```ruby
form: {
  fields: [
    { key: :name, label: "名称", required: true, help_text: "建议使用业务可读名称" },
    {
      key: :slug,
      label: "Slug",
      prepopulate_from: [:name],
      prepopulate_separator: "-",
      help_text: "会根据名称自动预填，可手动修改"
    },
    {
      key: :key,
      label: "标识",
      disabled_on_edit: true,
      help_text: "创建后保持稳定，避免权限代码失效"
    },
    {
      key: :created_at,
      label: "创建时间",
      read_only: true
    }
  ]
}
```

以及列表过滤：

```ruby
filter_fields: [
  { key: :status, label: "状态", type: :select, options: %w[draft published] },
  { key: :created_at, label: "创建时间", type: :date_range }
]
```

### 3.3) 列表快速编辑（`list_editable`）

```ruby
table: {
  list_editable: [:name, :enabled],
  columns: [
    { key: :name, label: "名称", editable: true },
    { key: :status, label: "状态" },
    { key: :enabled, label: "启用", editable: true }
  ]
}
```

说明：
- `list_editable` 或 `columns[*].editable: true` 都可以开启列表内快速编辑
- 当前支持字段类型：`text`、`number`、`boolean`、`select`
- 标记为只读（`read_only` / `disabled_on_edit`）的字段会自动排除

### 4) 在 controller 覆盖配置（可选）

你也可以在 controller 里追加/覆盖模型配置：

```ruby
admin_crud_for Product,
  page: { title: "商品后台" },
  sort_fields: [{ key: :updated_at, label: "更新时间" }]
```

### 5) layout 指定方式

- 默认通用页面使用后台 `AdminLayout`。
- 你可以通过 `admin_crud_for Product, component: "Your/CustomCrudPage"` 切换到自定义页面组件（用于不同 layout 或交互风格）。
- 如果只需要标题变化，直接改 `page.title` 即可，页面头部会自动同步。

### 6) 已落地示例

`ApiEndpointsController`、`RolesController`、`PermissionsController` 已切换为通用 CRUD 模式，可直接参考：

- `app/controllers/api_endpoints_controller.rb`
- `app/controllers/roles_controller.rb`
- `app/controllers/permissions_controller.rb`
- `app/models/api_endpoint.rb`
- `app/models/role.rb`
- `app/models/permission.rb`

## 登录与身份扩展

- 登录入口字段为 `login`，可输入「用户名」或「邮箱」。
- 登录地址为 `/admin/login`。
- `users` 表新增 `username`（唯一索引）。
- 引入 `auth_identities` 表用于多登录方式扩展：
  - `provider`：`password/github/google/wechat/phone`
  - `uid`：第三方平台唯一标识
  - `meta`：平台扩展信息（JSON）
- 当前默认会为本地账号创建 `provider=password` 的身份记录，后续接 GitHub/Google/微信/手机号时只需新增 OAuth/验证码流程并写入 `auth_identities`，不需要重构主用户表。

## 统一消息提示与实时通知

- 页面内操作反馈：
  - 仍使用 Inertia flash（`notice/alert`）+ Ant Design `message`。
- 实时通知：
  - 使用 Rails Action Cable（`/cable`）+ `NotificationsChannel`。
  - 服务端通过 `UserNotifications::Publisher.deliver!` 创建并广播通知。
  - 前端在后台布局中订阅通知，使用 Ant Design `notification` 弹出提示，并在右上角通知面板显示未读数量与历史消息。
- 已提供接口：
  - `PATCH /admin/notifications/mark-all-read`：标记当前用户通知为已读。

## 权限约定

权限键使用 `resource.action` 格式，例如：

- `users.read`
- `users.create`
- `roles.update`
- `api_endpoints.destroy`

Pundit 默认会把模型类名转为复数资源名，例如 `ApiEndpoint` 对应 `api_endpoints`。`super_admin` 角色拥有全部权限。

## API

所有 API controller 放在 `app/controllers/api` 下。当前示例：

- `GET /api/v1/health`
- `GET /api/v1/users`

如果设置了 `ADMIN_API_KEY`，API 请求需要使用 Bearer Token。

## 检查

```sh
yarn run check
bin/rails zeitwerk:check
bin/rails test
bin/vite build
```
