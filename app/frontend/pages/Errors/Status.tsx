import { Head, Link } from '@inertiajs/react'
import { Button, Result } from 'antd'

type ErrorStatusProps = {
  status: number
  title: string
  subtitle: string
}

export default function ErrorStatus({ status, title, subtitle }: ErrorStatusProps) {
  return (
    <main className="error-page">
      <Head title={`${status}`} />
      <section className="error-panel">
        <Result
          status={status === 500 ? '500' : status === 403 ? '403' : status === 404 ? '404' : 'warning'}
          title={`${status} ${title}`}
          subTitle={subtitle}
          extra={
            <Link href="/">
              <Button type="primary">返回工作台</Button>
            </Link>
          }
        />
      </section>
    </main>
  )
}
