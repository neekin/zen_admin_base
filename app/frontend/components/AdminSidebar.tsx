import { Link } from '@inertiajs/react'
import { Layout, Menu } from 'antd'
import type { MenuProps } from 'antd'
import { useMemo } from 'react'
import {
  defaultAdminNavigation,
  resolveSelectedNavKey,
  type AdminNavigationItem,
} from '../config/adminNavigation'

const { Sider } = Layout

type AdminSidebarProps = {
  collapsed: boolean
  onCollapse: (collapsed: boolean) => void
  can: (permission: string) => boolean
  items?: AdminNavigationItem[]
  brandTitle?: string
  brandSubtitle?: string
  brandMark?: string
}

export default function AdminSidebar({
  collapsed,
  onCollapse,
  can,
  items = defaultAdminNavigation,
  brandTitle = 'Zen Admin',
  brandSubtitle = 'Admin Console',
  brandMark = 'Z',
}: AdminSidebarProps) {
  const visibleItems = useMemo(
    () => items.filter((item) => !item.permission || can(item.permission)),
    [can, items],
  )

  const menuItems: MenuProps['items'] = useMemo(
    () =>
      visibleItems.map((item) => ({
        key: item.key,
        icon: item.icon,
        label: <Link href={item.href}>{item.label}</Link>,
      })),
    [visibleItems],
  )

  const pathname = typeof window === 'undefined' ? '/' : window.location.pathname

  return (
    <Sider
      breakpoint="lg"
      className="admin-sider"
      collapsed={collapsed}
      collapsible
      onCollapse={onCollapse}
      width={248}
    >
      <div className="admin-brand">
        <div className="admin-brand-mark">{brandMark}</div>
        {!collapsed && (
          <div>
            <div className="admin-brand-title">{brandTitle}</div>
            <div className="admin-brand-subtitle">{brandSubtitle}</div>
          </div>
        )}
      </div>
      <Menu
        className="admin-menu"
        items={menuItems}
        mode="inline"
        selectedKeys={[resolveSelectedNavKey(pathname, visibleItems)]}
        theme="dark"
      />
    </Sider>
  )
}
