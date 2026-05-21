# 类似 Django admin.py：在这里注册模型即可自动生成后台 CRUD 路由和入口
Admin::ResourceRegistry.register(
  Role,
  label: "角色",
  icon: "SafetyCertificateOutlined",
  priority: 30
)

Admin::ResourceRegistry.register(
  Permission,
  label: "权限",
  icon: "KeyOutlined",
  priority: 40
)

Admin::ResourceRegistry.register(
  Tag,
  label: "标签",
  icon: "TagsOutlined",
  priority: 50
)

Admin::ResourceRegistry.register(
  ApiEndpoint,
  path: "api-endpoints",
  label: "API",
  icon: "ApiOutlined",
  priority: 60
)
