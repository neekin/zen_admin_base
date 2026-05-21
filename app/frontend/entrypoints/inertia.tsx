import { createInertiaApp } from '@inertiajs/react'
import { App as AntApp, ConfigProvider } from 'antd'
import zhCN from 'antd/locale/zh_CN'
import { ReactNode, useEffect, useMemo, useState } from 'react'
import 'antd/dist/reset.css'
import '../styles/admin.css'
import { getTheme, themeNames, type ThemeName } from '../theme/antdTheme'
import { ThemeContext } from '../theme/themeContext'

const THEME_STORAGE_KEY = 'zen_admin_theme'

const resolveInitialTheme = (): ThemeName => {
  if (typeof window === 'undefined') return 'blue'
  const cachedTheme = window.localStorage.getItem(THEME_STORAGE_KEY) as ThemeName | null
  return cachedTheme && themeNames.includes(cachedTheme) ? cachedTheme : 'blue'
}

function RootProviders({ children }: { children: ReactNode }) {
  const [themeName, setThemeName] = useState<ThemeName>(resolveInitialTheme)
  const themeConfig = useMemo(() => getTheme(themeName), [themeName])

  useEffect(() => {
    window.localStorage.setItem(THEME_STORAGE_KEY, themeName)
  }, [themeName])

  useEffect(() => {
    document.documentElement.setAttribute('data-admin-theme', themeName)
  }, [themeName])

  return (
    <ThemeContext.Provider value={{ themeName, setThemeName }}>
      <ConfigProvider locale={zhCN} theme={themeConfig}>
        <AntApp>{children}</AntApp>
      </ConfigProvider>
    </ThemeContext.Provider>
  )
}

void createInertiaApp({
  pages: '../pages',

  strictMode: true,
  title: (title) => (title ? `${title} · Zen Admin Base` : 'Zen Admin Base'),
  progress: {
    color: '#0094ff',
  },
  withApp: (app) => <RootProviders>{app}</RootProviders>,

  defaults: {
    form: {
      forceIndicesArrayFormatInFormData: false,
      withAllErrors: true,
    },
    visitOptions: () => {
      return { queryStringArrayFormat: 'brackets' }
    },
  },
}).catch((error) => {
  // This ensures this entrypoint is only loaded on Inertia pages
  // by checking for the presence of the root element (#app by default).
  // Feel free to remove this `catch` if you don't need it.
  if (document.getElementById('app')) {
    throw error
  } else {
    console.error(
      'Missing root element.\n\n' +
      'If you see this error, it probably means you loaded Inertia.js on non-Inertia pages.\n' +
      'Consider moving <%= vite_typescript_tag "inertia.tsx" %> to the Inertia-specific layout instead.',
    )
  }
})
