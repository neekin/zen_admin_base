import {
  BellOutlined,
  CheckOutlined,
  LogoutOutlined,
  UserOutlined,
} from '@ant-design/icons'
import { router, usePage } from '@inertiajs/react'
import { App, Avatar, Badge, Button, Dropdown, Empty, Layout, Segmented, Space, Typography } from 'antd'
import type { MenuProps } from 'antd'
import { ReactNode, useEffect, useMemo, useState } from 'react'
import { buildAdminNavigation, type AdminNavigationItem } from '../config/adminNavigation'
import { usePermissions } from '../hooks/usePermissions'
import { themeLabels, themeNames, type ThemeName } from '../theme/antdTheme'
import { useAdminTheme } from '../theme/themeContext'
import type { RealtimeNotification, SharedProps } from '../types/app'
import AdminSidebar from './AdminSidebar'

const { Header, Content } = Layout

type AdminLayoutProps = {
  title: string
  children: ReactNode
  navigationItems?: AdminNavigationItem[]
}

type NotificationCableEnvelope = {
  event?: string
  notification?: RealtimeNotification
  unreadCount?: number
}

function cableUrl() {
  const scheme = window.location.protocol === 'https:' ? 'wss' : 'ws'
  return `${scheme}://${window.location.host}/cable`
}

function formatTime(iso?: string) {
  if (!iso) return ''
  return new Date(iso).toLocaleString()
}

export default function AdminLayout({ title, children, navigationItems }: AdminLayoutProps) {
  const { props } = usePage() as unknown as { props: SharedProps }
  const { message, notification } = App.useApp()
  const { can, currentUser } = usePermissions()
  const { themeName, setThemeName } = useAdminTheme()
  const [collapsed, setCollapsed] = useState(false)
  const [notifications, setNotifications] = useState<RealtimeNotification[]>(props.notifications.recent || [])
  const [unreadCount, setUnreadCount] = useState(props.notifications.unreadCount || 0)
  const resolvedNavigation = useMemo(
    () => navigationItems || buildAdminNavigation(props.admin?.registeredResources || []),
    [navigationItems, props.admin?.registeredResources],
  )

  useEffect(() => {
    if (props.flash.notice) message.success(props.flash.notice)
    if (props.flash.alert) message.error(props.flash.alert)
  }, [message, props.flash.alert, props.flash.notice])

  useEffect(() => {
    setNotifications(props.notifications.recent || [])
    setUnreadCount(props.notifications.unreadCount || 0)
  }, [props.notifications.recent, props.notifications.unreadCount])

  useEffect(() => {
    if (!currentUser) return

    const identifier = JSON.stringify({ channel: 'NotificationsChannel' })
    let socket: WebSocket | null = null
    let reconnectTimer: number | null = null
    let closedByClient = false

    const upsertNotification = (incoming: RealtimeNotification, nextUnreadCount?: number) => {
      setNotifications((prev) => [incoming, ...prev.filter((item) => item.id !== incoming.id)].slice(0, 20))
      setUnreadCount((prev) => (typeof nextUnreadCount === 'number' ? nextUnreadCount : prev + 1))

      if (incoming.kind === 'success') {
        notification.success({ message: incoming.title, description: incoming.body })
      } else if (incoming.kind === 'warning') {
        notification.warning({ message: incoming.title, description: incoming.body })
      } else if (incoming.kind === 'error') {
        notification.error({ message: incoming.title, description: incoming.body })
      } else {
        notification.info({ message: incoming.title, description: incoming.body })
      }
    }

    const connect = () => {
      socket = new WebSocket(cableUrl(), ['actioncable-v1-json', 'actioncable-unsupported'])

      socket.onopen = () => {
        socket?.send(JSON.stringify({ command: 'subscribe', identifier }))
      }

      socket.onmessage = (event) => {
        let payload: { type?: string; message?: NotificationCableEnvelope }
        try {
          payload = JSON.parse(event.data) as { type?: string; message?: NotificationCableEnvelope }
        } catch {
          return
        }

        if (payload.type) return

        const messagePayload = payload.message
        if (!messagePayload) return

        if (messagePayload.event !== 'notification.created' || !messagePayload.notification) return

        upsertNotification(messagePayload.notification, messagePayload.unreadCount)
      }

      socket.onclose = () => {
        if (closedByClient) return

        reconnectTimer = window.setTimeout(connect, 3000)
      }
    }

    connect()

    return () => {
      closedByClient = true
      if (reconnectTimer) window.clearTimeout(reconnectTimer)
      socket?.close()
    }
  }, [currentUser?.id, notification])

  const markAllAsRead = async () => {
    const csrfToken = document.querySelector<HTMLMetaElement>("meta[name='csrf-token']")?.content
    const response = await fetch('/admin/notifications/mark-all-read', {
      method: 'PATCH',
      headers: {
        Accept: 'application/json',
        'X-CSRF-Token': csrfToken || '',
      },
      credentials: 'same-origin',
    })

    if (!response.ok) {
      message.error('标记已读失败，请稍后重试。')
      return
    }

    const now = new Date().toISOString()
    setUnreadCount(0)
    setNotifications((prev) => prev.map((item) => ({ ...item, readAt: item.readAt || now })))
    message.success('已全部标记为已读。')
  }

  const userMenu: MenuProps['items'] = [
    {
      key: 'logout',
      icon: <LogoutOutlined />,
      label: '退出登录',
      onClick: () => router.delete('/admin/session'),
    },
  ]

  const notificationContent = (
    <div className="admin-notification-panel">
      <div className="admin-notification-head">
        <Typography.Text strong>消息通知</Typography.Text>
        <Button
          disabled={unreadCount === 0}
          icon={<CheckOutlined />}
          size="small"
          type="text"
          onClick={() => {
            void markAllAsRead()
          }}
        >
          全部已读
        </Button>
      </div>
      {notifications.length === 0 ? (
        <div className="admin-notification-empty">
          <Empty description="暂无通知" image={Empty.PRESENTED_IMAGE_SIMPLE} />
        </div>
      ) : (
        <div className="admin-notification-list">
          {notifications.map((item) => (
            <div key={item.id} className={`admin-notification-item ${item.readAt ? 'is-read' : 'is-unread'}`}>
              <Typography.Text strong={!item.readAt}>{item.title}</Typography.Text>
              {item.body && <Typography.Paragraph>{item.body}</Typography.Paragraph>}
              <Typography.Text type="secondary">{formatTime(item.createdAt)}</Typography.Text>
            </div>
          ))}
        </div>
      )}
    </div>
  )

  const breadcrumbTail = title === '工作台' ? '概览' : title

  return (
    <Layout className="admin-shell">
      <AdminSidebar
        can={can}
        collapsed={collapsed}
        items={resolvedNavigation}
        onCollapse={setCollapsed}
      />

      <Layout className="admin-main">
        <Header className="admin-header">
          <div className="admin-header-left">
            <Typography.Text className="admin-breadcrumb">
              工作台
              <span className="admin-breadcrumb-sep">&gt;</span>
              {breadcrumbTail}
            </Typography.Text>
          </div>
          <Space className="admin-header-right" size={14}>
            <Segmented
              className="theme-switcher"
              options={themeNames.map((name) => ({ label: themeLabels[name], value: name }))}
              value={themeName}
              onChange={(value) => setThemeName(value as ThemeName)}
            />
            <Dropdown dropdownRender={() => notificationContent} trigger={['click']}>
              <Button type="text" className="admin-notification-trigger">
                <Badge count={unreadCount} size="small">
                  <BellOutlined />
                </Badge>
              </Button>
            </Dropdown>
            <Dropdown menu={{ items: userMenu }} trigger={['click']}>
              <Button type="text" className="admin-user">
                <Avatar size={28} icon={<UserOutlined />} />
                <span>{currentUser?.name}</span>
              </Button>
            </Dropdown>
          </Space>
        </Header>
        <Content className="admin-content">{children}</Content>
      </Layout>
    </Layout>
  )
}
