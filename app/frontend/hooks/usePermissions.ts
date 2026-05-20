import { usePage } from '@inertiajs/react'
import type { SharedProps } from '../types/app'

export function usePermissions() {
  const { props } = usePage() as unknown as { props: SharedProps }
  const currentUser = props.auth.currentUser
  const permissions = props.auth.permissions || []
  const isSuperAdmin = currentUser?.roleKeys.includes('super_admin') ?? false

  return {
    can: (permission: string) => isSuperAdmin || permissions.includes(permission),
    currentUser,
    isSuperAdmin,
    permissions,
  }
}
