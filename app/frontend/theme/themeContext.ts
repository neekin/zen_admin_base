import { createContext, useContext } from 'react'
import type { ThemeName } from './antdTheme'

type ThemeContextValue = {
  themeName: ThemeName
  setThemeName: (theme: ThemeName) => void
}

export const ThemeContext = createContext<ThemeContextValue | null>(null)

export const useAdminTheme = () => {
  const context = useContext(ThemeContext)
  if (!context) throw new Error('useAdminTheme 必须在 ThemeContext Provider 内使用。')
  return context
}
