import { ArrowRightOutlined } from '@ant-design/icons'
import { Head, Link } from '@inertiajs/react'
import { Button, Space, Typography } from 'antd'

export default function HomeIndex() {
  return (
    <div
      style={{
        minHeight: '100vh',
        padding: '48px 28px',
        background: '#f5f8fc',
      }}
    >
      <Head title="Zen Platform" />

      <div style={{ maxWidth: 980, margin: '0 auto', display: 'grid', gap: 22 }}>
        <div>
          <Typography.Text type="secondary">平台入口</Typography.Text>
          <Typography.Title level={1} style={{ margin: '8px 0 0', letterSpacing: 0 }}>
            Zen Platform
          </Typography.Title>
          <Typography.Paragraph style={{ fontSize: 16, marginTop: 10 }}>
            根目录用于承载宣传页、商城、CMS 等业务入口。后台管理系统已迁移到 /admin。
          </Typography.Paragraph>
        </div>

        <Space wrap>
          <Link href="/admin/login">
            <Button icon={<ArrowRightOutlined />} size="large" type="primary">
              进入后台
            </Button>
          </Link>
        </Space>
      </div>
    </div>
  )
}
