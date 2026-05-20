import type { ReactNode } from 'react'

export type PageWithLayout<P = object> = ((props: P) => ReactNode) & {
  layout?: (page: ReactNode) => ReactNode
}
