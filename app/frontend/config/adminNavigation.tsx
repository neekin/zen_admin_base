import {
  ApiOutlined,
  AppstoreOutlined,
  DashboardOutlined,
  KeyOutlined,
  SafetyCertificateOutlined,
  TagsOutlined,
  TeamOutlined,
} from '@ant-design/icons'
import type { ReactNode } from 'react'
import type { RegisteredAdminResource } from '../types/app'

export type AdminNavigationItem = {
  key: string
  label: string
  href: string
  icon?: ReactNode
  permission?: string | null
  exact?: boolean
  activePaths?: string[]
}

const fixedAdminNavigation: AdminNavigationItem[] = [
  { key: '/admin', label: '工作台', href: '/admin', icon: <DashboardOutlined />, permission: null, exact: true },
  { key: '/admin/users', label: '用户', href: '/admin/users', icon: <TeamOutlined />, permission: 'users.read' },
]

const registeredIconMap: Record<string, ReactNode> = {
  ApiOutlined: <ApiOutlined />,
  SafetyCertificateOutlined: <SafetyCertificateOutlined />,
  KeyOutlined: <KeyOutlined />,
  TagsOutlined: <TagsOutlined />,
  TeamOutlined: <TeamOutlined />,
  DashboardOutlined: <DashboardOutlined />,
}

function resolveRegisteredIcon(icon?: string) {
  if (!icon) return <AppstoreOutlined />
  return registeredIconMap[icon] || <AppstoreOutlined />
}

export const buildAdminNavigation = (registeredResources: RegisteredAdminResource[] = []): AdminNavigationItem[] => {
  const fixedPaths = new Set(fixedAdminNavigation.map((item) => item.href))
  const dynamicItems: AdminNavigationItem[] = registeredResources
    .filter((item) => item.href?.startsWith('/admin/') && !fixedPaths.has(item.href))
    .map((item) => ({
      key: item.href,
      label: item.label,
      href: item.href,
      icon: resolveRegisteredIcon(item.icon),
      permission: item.permission || null,
    }))

  return [ ...fixedAdminNavigation, ...dynamicItems ]
}

export const defaultAdminNavigation: AdminNavigationItem[] = buildAdminNavigation()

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
