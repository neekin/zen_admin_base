import { DeleteOutlined, EditOutlined, PlusOutlined } from '@ant-design/icons'
import { Head, router } from '@inertiajs/react'
import { Button, Form, Input, Modal, Popconfirm, Select, Space, Switch, Table, Tag, Typography } from 'antd'
import type { ColumnsType } from 'antd/es/table'
import type { ReactNode } from 'react'
import { useState } from 'react'
import AdminLayout from '../../components/AdminLayout'
import { usePermissions } from '../../hooks/usePermissions'
import type { RoleOption } from '../../types/app'
import type { PageWithLayout } from '../../types/page'

type UserRecord = {
  id: number
  name: string
  username: string
  email: string
  active: boolean
  roleIds: number[]
  roles: string[]
  lastSignInAt?: string
  createdAt: string
}

type UserFormValues = {
  name: string
  username: string
  email: string
  password?: string
  password_confirmation?: string
  active: boolean
  role_ids: number[]
}

type UsersProps = {
  users: UserRecord[]
  roles: RoleOption[]
}

const UsersIndex: PageWithLayout<UsersProps> = ({ users, roles }) => {
  const [form] = Form.useForm<UserFormValues>()
  const { can, currentUser } = usePermissions()
  const [open, setOpen] = useState(false)
  const [saving, setSaving] = useState(false)
  const [editing, setEditing] = useState<UserRecord | null>(null)

  const createUser = () => {
    setEditing(null)
    form.resetFields()
    form.setFieldsValue({ active: true, role_ids: [] })
    setOpen(true)
  }

  const editUser = (record: UserRecord) => {
    setEditing(record)
    form.setFieldsValue({
      name: record.name,
      username: record.username,
      email: record.email,
      active: record.active,
      role_ids: record.roleIds,
      password: '',
      password_confirmation: '',
    })
    setOpen(true)
  }

  const submit = (values: UserFormValues) => {
    const payload = {
      ...values,
      role_ids: values.role_ids || [],
    }

    if (editing && !payload.password) {
      delete payload.password
      delete payload.password_confirmation
    }

    const options = {
      preserveScroll: true,
      onStart: () => setSaving(true),
      onFinish: () => setSaving(false),
      onSuccess: () => setOpen(false),
    }

    if (editing) {
      router.patch(`/admin/users/${editing.id}`, { user: payload }, options)
    } else {
      router.post('/admin/users', { user: payload }, options)
    }
  }

  const columns: ColumnsType<UserRecord> = [
    {
      title: '用户',
      dataIndex: 'name',
      render: (name: string, record) => (
        <Space orientation="vertical" size={0}>
          <Typography.Text strong>{name}</Typography.Text>
          <Typography.Text type="secondary">@{record.username}</Typography.Text>
          <Typography.Text type="secondary">{record.email}</Typography.Text>
        </Space>
      ),
    },
    {
      title: '角色',
      dataIndex: 'roles',
      render: (roleNames: string[]) => (
        <Space size={[4, 4]} wrap>
          {roleNames.map((role) => (
            <Tag key={role}>{role}</Tag>
          ))}
        </Space>
      ),
    },
    {
      title: '状态',
      dataIndex: 'active',
      width: 120,
      render: (active: boolean) => <Tag color={active ? 'success' : 'default'}>{active ? '启用' : '停用'}</Tag>,
    },
    {
      title: '最近登录',
      dataIndex: 'lastSignInAt',
      width: 190,
      render: (value?: string) => (value ? new Date(value).toLocaleString() : '未登录'),
    },
    {
      title: '操作',
      key: 'actions',
      align: 'right',
      width: 180,
      render: (_, record) => (
        <Space>
          {can('users.update') && (
            <Button icon={<EditOutlined />} onClick={() => editUser(record)} />
          )}
          {can('users.destroy') && currentUser?.id !== record.id && (
            <Popconfirm
              title="删除用户"
              description="此操作不可撤销。"
              onConfirm={() => router.delete(`/admin/users/${record.id}`, { preserveScroll: true })}
            >
              <Button danger icon={<DeleteOutlined />} />
            </Popconfirm>
          )}
        </Space>
      ),
    },
  ]

  return (
    <div className="page-stack">
      <Head title="用户" />
      <div className="toolbar">
        <div className="toolbar-copy">
          <Typography.Title level={2}>用户管理</Typography.Title>
          <Typography.Paragraph>维护后台账号、启停状态和角色授权。</Typography.Paragraph>
        </div>
        {can('users.create') && (
          <Button icon={<PlusOutlined />} onClick={createUser} type="primary">
            新建用户
          </Button>
        )}
      </div>

      <div className="admin-panel">
        <Table columns={columns} dataSource={users} rowKey="id" />
      </div>

      <Modal
        confirmLoading={saving}
        destroyOnHidden
        forceRender
        onCancel={() => setOpen(false)}
        onOk={() => form.submit()}
        open={open}
        title={editing ? '编辑用户' : '新建用户'}
        width={620}
      >
        <Form form={form} layout="vertical" onFinish={submit}>
          <Form.Item label="姓名" name="name" rules={[{ required: true, message: '请输入姓名' }]}>
            <Input />
          </Form.Item>
          <Form.Item
            label="用户名"
            name="username"
            rules={[
              { required: true, message: '请输入用户名' },
              { pattern: /^[a-z0-9][a-z0-9_.-]*$/, message: '仅支持小写字母、数字、点、下划线和短横线' },
              { min: 3, message: '用户名至少 3 位' },
              { max: 32, message: '用户名最多 32 位' },
            ]}
          >
            <Input autoComplete="username" />
          </Form.Item>
          <Form.Item
            label="邮箱"
            name="email"
            rules={[
              { required: true, message: '请输入邮箱' },
              { type: 'email', message: '邮箱格式不正确' },
            ]}
          >
            <Input />
          </Form.Item>
          <Form.Item
            label={editing ? '新密码' : '密码'}
            name="password"
            rules={editing ? [] : [{ required: true, message: '请输入密码' }]}
          >
            <Input.Password autoComplete="new-password" />
          </Form.Item>
          <Form.Item
            label="确认密码"
            name="password_confirmation"
            dependencies={['password']}
            rules={[
              ({ getFieldValue }) => ({
                validator(_, value) {
                  if (!getFieldValue('password') || getFieldValue('password') === value) return Promise.resolve()
                  return Promise.reject(new Error('两次密码不一致'))
                },
              }),
            ]}
          >
            <Input.Password autoComplete="new-password" />
          </Form.Item>
          <Form.Item label="角色" name="role_ids">
            <Select
              mode="multiple"
              options={roles.map((role) => ({ label: role.name, value: role.id }))}
              placeholder="选择角色"
            />
          </Form.Item>
          <Form.Item label="启用" name="active" valuePropName="checked">
            <Switch />
          </Form.Item>
        </Form>
      </Modal>
    </div>
  )
}

UsersIndex.layout = (page: ReactNode) => <AdminLayout title="用户">{page}</AdminLayout>

export default UsersIndex
