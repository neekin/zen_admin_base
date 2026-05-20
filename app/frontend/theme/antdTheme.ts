import type { ThemeConfig } from 'antd'

export type ThemeName = 'blue' | 'orange' | 'red'

const baseToken = {
  colorText: '#1f2937',
  colorTextSecondary: '#6b7280',
  colorBgBase: '#f5f8fc',
  colorBgLayout: '#f5f8fc',
  colorBgContainer: '#ffffff',
  colorBorder: '#e6edf5',
  borderRadius: 10,
  borderRadiusLG: 16,
  controlHeight: 38,
  boxShadow: '0 6px 18px rgba(15,23,42,0.06)',
  fontSize: 14,
}

export const themeNames: ThemeName[] = ['blue', 'orange', 'red']

export const themeLabels: Record<ThemeName, string> = {
  blue: '传智蓝',
  orange: '富卫橙',
  red: '汇丰红',
}

const getBrandColor = (theme: ThemeName) => {
  switch (theme) {
    case 'blue':
      return '#0094ff'
    case 'orange':
      return 'rgb(232,119,34)'
    case 'red':
      return '#db0011'
  }
}

export const getTheme = (theme: ThemeName): ThemeConfig => {
  const primary = getBrandColor(theme)

  return {
    token: {
      ...baseToken,
      colorPrimary: primary,
      colorInfo: primary,
      colorLink: primary,
      colorLinkHover: primary,
      colorPrimaryHover: theme === 'blue' ? '#33a9ff' : theme === 'orange' ? '#f08c3a' : '#ff4d4f',
      colorPrimaryActive: theme === 'blue' ? '#0077e6' : theme === 'orange' ? '#c65e1d' : '#b3000f',
    },
    components: {
      Layout: {
        bodyBg: '#f5f8fc',
        headerBg: '#ffffff',
        siderBg: primary,
        triggerBg: primary,
        triggerColor: '#ffffff',
      },
      Menu: {
        darkItemBg: 'transparent',
        darkItemSelectedBg: 'rgba(255,255,255,0.16)',
        darkItemColor: 'rgba(255,255,255,0.88)',
        darkItemSelectedColor: '#ffffff',
        itemBorderRadius: 10,
      },
      Button: {
        borderRadius: 10,
        primaryShadow: `0 6px 16px ${hexToRgba(primary, 0.25)}`,
      },
      Input: {
        borderRadius: 10,
        activeBorderColor: primary,
        hoverBorderColor: primary,
        activeShadow: `0 0 0 2px ${hexToRgba(primary, 0.12)}`,
      },
      Select: {
        activeBorderColor: primary,
        activeOutlineColor: hexToRgba(primary, 0.12),
      },
      DatePicker: {
        activeBorderColor: primary,
        activeShadow: `0 0 0 2px ${hexToRgba(primary, 0.12)}`,
      },
      Tabs: {
        itemSelectedColor: primary,
        inkBarColor: primary,
      },
      Pagination: {
        colorPrimary: primary,
      },
      Tag: {
        borderRadiusSM: 999,
      },
    },
  }
}

export const hexToRgba = (color: string, alpha: number) => {
  if (color.startsWith('#')) {
    const hex = color.replace('#', '')
    const normalized = hex.length === 3 ? hex.split('').map((char) => `${char}${char}`).join('') : hex
    const bigint = Number.parseInt(normalized, 16)
    const r = (bigint >> 16) & 255
    const g = (bigint >> 8) & 255
    const b = bigint & 255
    return `rgba(${r}, ${g}, ${b}, ${alpha})`
  }

  if (color.startsWith('rgb')) {
    return color.replace('rgb', 'rgba').replace(')', `, ${alpha})`)
  }

  return color
}
