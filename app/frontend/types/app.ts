export type CurrentUser = {
  id: number
  name: string
  username: string
  email: string
  active: boolean
  roles: string[]
  roleKeys: string[]
}

export type RealtimeNotification = {
  id: number
  kind: 'info' | 'success' | 'warning' | 'error'
  title: string
  body?: string | null
  metadata: Record<string, unknown>
  readAt?: string | null
  createdAt: string
}

export type RegisteredAdminResource = {
  key: string
  label: string
  href: string
  permission: string
  icon?: string
}

export type SharedProps = {
  auth: {
    currentUser: CurrentUser | null
    permissions: string[]
  }
  admin: {
    registeredResources: RegisteredAdminResource[]
  }
  notifications: {
    unreadCount: number
    recent: RealtimeNotification[]
  }
  flash: {
    notice?: string
    alert?: string
  }
}

export type RoleOption = {
  id: number
  name: string
  key: string
}

export type PermissionOption = {
  id: number
  name: string
  key: string
  resource: string
  action: string
}
