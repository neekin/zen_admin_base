import {
  ApiOutlined,
  DashboardOutlined,
  KeyOutlined,
  SafetyCertificateOutlined,
  TeamOutlined,
} from '@ant-design/icons'
import type { ReactNode } from 'react'

export type AdminNavigationItem = {
  key: string
  label: string
  href: string
  icon?: ReactNode
  permission?: string | null
  exact?: boolean
  activePaths?: string[]
}

export const defaultAdminNavigation: AdminNavigationItem[] = [
  { key: '/admin', label: '工作台', href: '/admin', icon: <DashboardOutlined />, permission: null, exact: true },
  { key: '/admin/users', label: '用户', href: '/admin/users', icon: <TeamOutlined />, permission: 'users.read' },
  { key: '/admin/roles', label: '角色', href: '/admin/roles', icon: <SafetyCertificateOutlined />, permission: 'roles.read' },
  { key: '/admin/permissions', label: '权限', href: '/admin/permissions', icon: <KeyOutlined />, permission: 'permissions.read' },
  {
    key: '/admin/api-endpoints',
    label: 'API',
    href: '/admin/api-endpoints',
    icon: <ApiOutlined />,
    permission: 'api_endpoints.read',
  },
]

const isNavItemActive = (item: AdminNavigationItem, pathname: string) => {
  const paths = item.activePaths?.length ? item.activePaths : [item.href]

  return paths.some((path) => {
    if (item.exact) return pathname === path
    return pathname === path || pathname.startsWith(`${path}/`)
  })
}

export const resolveSelectedNavKey = (pathname: string, items: AdminNavigationItem[]) => {
  const matched = items.find((item) => isNavItemActive(item, pathname))
  return matched?.key || items[0]?.key || '/admin'
}
