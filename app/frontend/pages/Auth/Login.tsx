import { LockOutlined, UserOutlined } from '@ant-design/icons'
import { Head, router, usePage } from '@inertiajs/react'
import { Alert, Button, Form, Input, Space, Typography } from 'antd'
import { useState } from 'react'
import type { SharedProps } from '../../types/app'

type LoginValues = {
  login: string
  password: string
}

export default function Login() {
  const { props } = usePage() as unknown as { props: SharedProps }
  const [loading, setLoading] = useState(false)

  const submit = (values: LoginValues) => {
    router.post(
      '/admin/login',
      { session: values },
      {
        onStart: () => setLoading(true),
        onFinish: () => setLoading(false),
      },
    )
  }

  return (
    <div className="login-page">
      <Head title="登录" />
      <section className="login-visual">
        <div>
          <Typography.Title level={1}>Zen Admin Base</Typography.Title>
          <Typography.Paragraph>
            Rails 原生会话、Inertia React 页面、Ant Design 工作台组件和 Pundit 权限控制已经组合好。
          </Typography.Paragraph>
        </div>
      </section>
      <section className="login-panel">
        <div className="login-form">
          <Space orientation="vertical" size={22} style={{ width: '100%' }}>
            <div>
              <Typography.Text className="admin-kicker">ADMIN CONSOLE</Typography.Text>
              <Typography.Title level={2} style={{ margin: '6px 0 0' }}>
                登录后台
              </Typography.Title>
            </div>
            {props.flash.alert && <Alert message={props.flash.alert} type="error" showIcon />}
            {props.flash.notice && <Alert message={props.flash.notice} type="success" showIcon />}
            <Form layout="vertical" size="large" onFinish={submit}>
              <Form.Item
                label="用户名或邮箱"
                name="login"
                rules={[{ required: true, message: '请输入用户名或邮箱' }]}
              >
                <Input autoComplete="username" placeholder="例如：admin 或 admin@example.com" prefix={<UserOutlined />} />
              </Form.Item>
              <Form.Item label="密码" name="password" rules={[{ required: true, message: '请输入密码' }]}>
                <Input.Password autoComplete="current-password" prefix={<LockOutlined />} />
              </Form.Item>
              <Button block htmlType="submit" loading={loading} type="primary">
                登录
              </Button>
            </Form>
          </Space>
        </div>
      </section>
    </div>
  )
}
