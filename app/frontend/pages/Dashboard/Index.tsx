import {
  ApiOutlined,
  KeyOutlined,
  SafetyCertificateOutlined,
  TeamOutlined,
} from '@ant-design/icons'
import { Head, Link } from '@inertiajs/react'
import { Button, Space, Table, Tag, Typography } from 'antd'
import type { ColumnsType } from 'antd/es/table'
import type { ReactNode } from 'react'
import AdminLayout from '../../components/AdminLayout'
import type { PageWithLayout } from '../../types/page'

type Metrics = {
  users: number
  activeUsers: number
  roles: number
  permissions: number
  apiEndpoints: number
  enabledApiEndpoints: number
}

type RecentUser = {
  id: number
  name: string
  email: string
  active: boolean
  roles: string[]
  lastSignInAt?: string
  createdAt: string
}

type ApiEndpoint = {
  id: number
  name: string
  path: string
  httpMethod: string
  enabled: boolean
  description?: string
}

type DashboardProps = {
  metrics: Metrics
  recentUsers: RecentUser[]
  apiEndpoints: ApiEndpoint[]
}

const metricItems = [
  ['用户总数', 'users', TeamOutlined],
  ['启用用户', 'activeUsers', TeamOutlined],
  ['角色', 'roles', SafetyCertificateOutlined],
  ['权限', 'permissions', KeyOutlined],
  ['API 配置', 'apiEndpoints', ApiOutlined],
  ['启用 API', 'enabledApiEndpoints', ApiOutlined],
] as const

const DashboardIndex: PageWithLayout<DashboardProps> = ({ metrics, recentUsers, apiEndpoints }) => {
  const userColumns: ColumnsType<RecentUser> = [
    { title: '姓名', dataIndex: 'name' },
    { title: '邮箱', dataIndex: 'email' },
    {
      title: '角色',
      dataIndex: 'roles',
      render: (roles: string[]) => (
        <Space size={[4, 4]} wrap>
          {roles.map((role) => (
            <Tag key={role}>{role}</Tag>
          ))}
        </Space>
      ),
    },
    {
      title: '状态',
      dataIndex: 'active',
      render: (active: boolean) => <Tag color={active ? 'success' : 'default'}>{active ? '启用' : '停用'}</Tag>,
    },
  ]

  const apiColumns: ColumnsType<ApiEndpoint> = [
    { title: '名称', dataIndex: 'name' },
    {
      title: '方法',
      dataIndex: 'httpMethod',
      width: 96,
      render: (method: string) => <Tag color="blue">{method}</Tag>,
    },
    { title: '路径', dataIndex: 'path' },
    {
      title: '状态',
      dataIndex: 'enabled',
      width: 96,
      render: (enabled: boolean) => <Tag color={enabled ? 'processing' : 'default'}>{enabled ? '启用' : '停用'}</Tag>,
    },
  ]

  return (
    <div className="page-stack">
      <Head title="工作台" />
      <section className="dashboard-hero">
        <Typography.Title level={1}>欢迎回来，Admin</Typography.Title>
        <Typography.Paragraph>这是您系统的管理概览</Typography.Paragraph>
      </section>

      <section className="metrics-grid">
        {metricItems.map(([label, key, Icon]) => (
          <div className="metric-tile" key={key}>
            <span className="metric-ornament">
              <Icon />
            </span>
            <span className="metric-corner">
              <Icon />
            </span>
            <span className="metric-label">{label}</span>
            <div className="metric-value">{metrics[key]}</div>
          </div>
        ))}
      </section>

      <section className="split-grid">
        <div className="admin-panel">
          <div className="admin-panel-header">
            <div className="admin-panel-header-main">
              <TeamOutlined />
              <Typography.Text className="admin-panel-title">最近用户</Typography.Text>
            </div>
            <Link href="/admin/users">
              <Button type="link">管理用户</Button>
            </Link>
          </div>
          <Table columns={userColumns} dataSource={recentUsers} pagination={false} rowKey="id" />
        </div>

        <div className="admin-panel">
          <div className="admin-panel-header">
            <div className="admin-panel-header-main">
              <ApiOutlined />
              <Typography.Text className="admin-panel-title">API 配置</Typography.Text>
            </div>
            <Link href="/admin/api-endpoints">
              <Button type="link">配置 API</Button>
            </Link>
          </div>
          <Table columns={apiColumns} dataSource={apiEndpoints} pagination={false} rowKey="id" size="small" />
        </div>
      </section>
    </div>
  )
}

DashboardIndex.layout = (page: ReactNode) => <AdminLayout title="工作台">{page}</AdminLayout>

export default DashboardIndex
