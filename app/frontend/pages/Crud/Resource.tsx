import {
  DeleteOutlined,
  DownloadOutlined,
  EditOutlined,
  FileSearchOutlined,
  PlusOutlined,
  ReloadOutlined,
  SearchOutlined,
} from '@ant-design/icons'
import type { FormDataConvertible } from '@inertiajs/core'
import { Head, router } from '@inertiajs/react'
import {
  App,
  Button,
  DatePicker,
  Drawer,
  Form,
  Input,
  Modal,
  Popconfirm,
  Select,
  Space,
  Switch,
  Table,
  Tag,
  Tooltip,
  Typography,
} from 'antd'
import type { ColumnsType } from 'antd/es/table'
import type { TablePaginationConfig } from 'antd/es/table/interface'
import dayjs from 'dayjs'
import type { Dayjs } from 'dayjs'
import type { ReactElement, ReactNode } from 'react'
import { useCallback, useEffect, useMemo, useState } from 'react'
import AdminLayout from '../../components/AdminLayout'
import type { PageWithLayout } from '../../types/page'

type CrudOption = {
  label: string
  value: string | number | boolean
}

type CrudFilterField = {
  key: string
  label: string
  type: 'text' | 'select' | 'boolean' | 'date_range'
  multiple?: boolean
  options?: CrudOption[]
}

type CrudSortField = {
  key: string
  label: string
}

type CrudColumn = {
  key: string
  label: string
  type: 'text' | 'number' | 'boolean' | 'datetime'
  width?: number
  ellipsis?: boolean
  editable?: boolean
}

type CrudFormField = {
  key: string
  label: string
  type: 'text' | 'textarea' | 'number' | 'boolean' | 'select' | 'datetime' | 'inline'
  required?: boolean
  placeholder?: string
  options?: CrudOption[]
  multiple?: boolean
  disabledOnEdit?: boolean
  readOnly?: boolean
  readOnlyOnCreate?: boolean
  helpText?: string
  prepopulateFrom?: string[]
  prepopulateSeparator?: string
}

type CrudRecord = {
  id: number | string
  [key: string]: unknown
}

type CrudQueryState = {
  q: string
  filters: Record<string, unknown>
  sortBy: string
  sortDirection: 'asc' | 'desc'
  page: number
  perPage: number
}

type CrudPagination = {
  page: number
  perPage: number
  total: number
  totalPages: number
  hasPrev: boolean
  hasNext: boolean
  perPageOptions: number[]
}

type CrudBulkAction = {
  key: string
  label: string
  kind: 'update' | 'destroy'
  requiresConfirm: boolean
}

type CrudAuditLog = {
  id: number
  action: string
  auditableId: number | string | null
  auditableType: string | null
  actor?: {
    id?: number
    name?: string
    username?: string
    email?: string
  } | null
  auditedChanges: Record<string, unknown>
  metadata: Record<string, unknown>
  createdAt: string
}

type CrudProps = {
  crud: {
    page: {
      title: string
      subtitle: string
    }
    query: CrudQueryState
    pagination: CrudPagination
    basePath: string
    paramKey: string
    permissions: {
      canCreate: boolean
      canUpdate: boolean
      canDestroy: boolean
    }
    bulk: {
      enabled: boolean
      actions: CrudBulkAction[]
    }
    export: {
      enabled: boolean
      path: string
      filename: string
    }
    audit: {
      enabled: boolean
      records: CrudAuditLog[]
    }
    search: {
      enabled: boolean
      placeholder: string
    }
    filters: CrudFilterField[]
    sorts: CrudSortField[]
    table: {
      columns: CrudColumn[]
    }
    form: {
      fields: CrudFormField[]
    }
    records: CrudRecord[]
  }
}

type FormPrimitive = string | number | boolean | null
type FormValue = FormPrimitive | FormPrimitive[]
type FormValues = Record<string, FormValue | undefined>
type QueryFormFilters = Record<string, unknown>
type QuerySubmitValues = { q?: string; filters?: QueryFormFilters; sortBy?: string; sortDirection?: 'asc' | 'desc' }

function formatCellValue(value: unknown, type: CrudColumn['type']) {
  if (value === null || value === undefined || value === '') return '-'

  if (type === 'boolean') {
    return <Tag color={value ? 'processing' : 'default'}>{value ? '是' : '否'}</Tag>
  }

  if (type === 'datetime') {
    return typeof value === 'string' ? new Date(value).toLocaleString() : '-'
  }

  return String(value)
}

function normalizeFilters(filters: Record<string, unknown>) {
  const normalized: Record<string, FormDataConvertible> = {}

  Object.entries(filters).forEach(([key, value]) => {
    if (value === undefined || value === null || value === '') return
    if (Array.isArray(value) && value.length === 0) return
    normalized[key] = value as FormDataConvertible
  })

  return normalized
}

function editableCellKey(recordId: string | number, key: string) {
  return `${recordId}:${key}`
}

function editableValuesEqual(left: unknown, right: unknown) {
  return JSON.stringify(left ?? null) === JSON.stringify(right ?? null)
}

function normalizeEditableValue(field: CrudFormField, value: unknown): FormPrimitive {
  if (value === undefined) return null
  if (field.type === 'boolean') return Boolean(value)
  if (field.type === 'select') {
    if (value === null || value === '') return null
    if (typeof value === 'string' || typeof value === 'number' || typeof value === 'boolean') return value
    return String(value)
  }
  if (field.type === 'number') {
    if (value === null || value === '') return null
    const parsed = Number(value)
    return Number.isNaN(parsed) ? null : parsed
  }
  if (value === null) return null
  return String(value)
}

function isDayjsValue(value: unknown): value is Dayjs {
  return dayjs.isDayjs(value)
}

function normalizeFilterValueForState(value: unknown): unknown {
  if (isDayjsValue(value)) return value.format('YYYY-MM-DD')
  if (Array.isArray(value)) return value.map((item) => normalizeFilterValueForState(item))
  return value
}

function normalizeFiltersForState(filters?: QueryFormFilters) {
  const normalized: QueryFormFilters = {}
  if (!filters) return normalized

  Object.entries(filters).forEach(([key, value]) => {
    if (value === undefined || value === null || value === '') return
    if (Array.isArray(value) && value.length === 0) return
    normalized[key] = normalizeFilterValueForState(value)
  })

  return normalized
}

function escapeRegex(value: string) {
  return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
}

function buildQueryFiltersForForm(filters: QueryFormFilters, filterFields: CrudFilterField[]) {
  const normalized: QueryFormFilters = {}
  const configMap = new Map(filterFields.map((item) => [item.key, item]))

  Object.entries(filters || {}).forEach(([key, value]) => {
    const config = configMap.get(key)
    if (!config) {
      normalized[key] = value
      return
    }

    if (config.type === 'date_range' && Array.isArray(value)) {
      const startText = String(value[0] || '').trim()
      const endText = String(value[1] || '').trim()
      const start = startText ? dayjs(startText) : null
      const finish = endText ? dayjs(endText) : null
      normalized[key] = [start?.isValid() ? start : null, finish?.isValid() ? finish : null]
      return
    }

    normalized[key] = value
  })

  return normalized
}

function slugifyValue(value: unknown, separator: string) {
  const escapedSeparator = escapeRegex(separator)

  return String(value || '')
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9\u4e00-\u9fa5]+/g, separator)
    .replace(new RegExp(`${escapedSeparator}{2,}`, 'g'), separator)
    .replace(new RegExp(`^${escapedSeparator}|${escapedSeparator}$`, 'g'), '')
}

function requiredMessage(field: CrudFormField) {
  if (field.type === 'select' || field.type === 'inline') return `请选择${field.label}`
  if (field.type === 'boolean') return `请设置${field.label}`
  return `请输入${field.label}`
}

function formatAuditAction(action: string) {
  if (action === 'create') return '创建'
  if (action === 'update') return '更新'
  if (action === 'destroy') return '删除'
  return action
}

function formatAuditChanges(changes: Record<string, unknown>) {
  const keys = Object.keys(changes || {})
  if (keys.length === 0) return '-'
  if (keys.length <= 3) return keys.join(', ')
  return `${keys.slice(0, 3).join(', ')} +${keys.length - 3}`
}

const CrudResourcePage: PageWithLayout<CrudProps> = ({ crud }) => {
  const { message } = App.useApp()
  const [queryForm] = Form.useForm()
  const [dataForm] = Form.useForm<FormValues>()
  const [modal, contextHolder] = Modal.useModal()
  const [open, setOpen] = useState(false)
  const [saving, setSaving] = useState(false)
  const [editing, setEditing] = useState<CrudRecord | null>(null)
  const [query, setQuery] = useState<CrudQueryState>(crud.query)
  const [selectedRowKeys, setSelectedRowKeys] = useState<Array<string | number>>([])
  const [bulkActionKey, setBulkActionKey] = useState<string | undefined>(crud.bulk.actions[0]?.key)
  const [auditOpen, setAuditOpen] = useState(false)
  const [auditTargetId, setAuditTargetId] = useState<number | string | null>(null)
  const [inlineCellValues, setInlineCellValues] = useState<Record<string, FormValue | undefined>>({})
  const [inlineCellSaving, setInlineCellSaving] = useState<Record<string, boolean>>({})

  useEffect(() => {
    setQuery(crud.query)
  }, [crud.query])

  useEffect(() => {
    queryForm.setFieldsValue({
      q: query.q,
      filters: buildQueryFiltersForForm(query.filters, crud.filters),
      sortBy: query.sortBy,
      sortDirection: query.sortDirection,
    })
  }, [crud.filters, query, queryForm])

  useEffect(() => {
    if (!crud.bulk.actions.find((item) => item.key === bulkActionKey)) {
      setBulkActionKey(crud.bulk.actions[0]?.key)
    }
  }, [bulkActionKey, crud.bulk.actions])

  useEffect(() => {
    setSelectedRowKeys([])
  }, [crud.records])

  useEffect(() => {
    const nextValues: Record<string, FormValue | undefined> = {}
    crud.records.forEach((record) => {
      crud.table.columns.forEach((column) => {
        if (!column.editable) return
        const key = editableCellKey(record.id, column.key)
        nextValues[key] = record[column.key] as FormValue | undefined
      })
    })
    setInlineCellValues(nextValues)
    setInlineCellSaving({})
  }, [crud.records, crud.table.columns])

  const applyQuery = (next: CrudQueryState) => {
    setQuery(next)
    const visitData: Record<string, FormDataConvertible> = {
      q: next.q || undefined,
      filters: normalizeFilters(next.filters || {}) as FormDataConvertible,
      sort_by: next.sortBy,
      sort_direction: next.sortDirection,
      page: next.page,
      per_page: next.perPage,
    }

    router.get(
      crud.basePath,
      visitData,
      { preserveState: true, preserveScroll: true, replace: true },
    )
  }

  const submitQuery = (values: QuerySubmitValues) => {
    applyQuery({
      q: values.q || '',
      filters: normalizeFiltersForState(values.filters),
      sortBy: values.sortBy || crud.query.sortBy,
      sortDirection: values.sortDirection || crud.query.sortDirection,
      page: 1,
      perPage: query.perPage || crud.pagination.perPage,
    })
  }

  const resetQuery = () => {
    applyQuery({
      q: '',
      filters: {},
      sortBy: crud.sorts[0]?.key || crud.query.sortBy,
      sortDirection: 'asc',
      page: 1,
      perPage: crud.pagination.perPageOptions[0] || crud.pagination.perPage,
    })
  }

  const openCreate = () => {
    setEditing(null)
    const initialValues: FormValues = {}
    dataForm.resetFields()
    crud.form.fields.forEach((field) => {
      if (field.type === 'boolean') initialValues[field.key] = false
      if (field.multiple || field.type === 'inline') initialValues[field.key] = []
    })
    dataForm.setFieldsValue(initialValues)
    setOpen(true)
  }

  const openEdit = (record: CrudRecord) => {
    setEditing(record)
    const values: FormValues = {}
    dataForm.resetFields()
    crud.form.fields.forEach((field) => {
      const currentValue = record[field.key] as FormValue | undefined
      if (field.multiple || field.type === 'inline') {
        values[field.key] = Array.isArray(currentValue) ? currentValue : []
      } else {
        values[field.key] = currentValue
      }
    })
    dataForm.setFieldsValue(values)
    setOpen(true)
  }

  const submitData = (values: FormValues) => {
    const payload: Record<string, FormDataConvertible> = {}
    Object.entries(values).forEach(([key, value]) => {
      payload[key] = value as FormDataConvertible
    })

    const options = {
      preserveScroll: true,
      onStart: () => setSaving(true),
      onFinish: () => setSaving(false),
      onSuccess: () => setOpen(false),
    }

    if (editing) {
      router.patch(`${crud.basePath}/${editing.id}`, { [crud.paramKey]: payload }, options)
    } else {
      router.post(crud.basePath, { [crud.paramKey]: payload }, options)
    }
  }

  const onDataFormValuesChange = (changedValues: FormValues, allValues: FormValues) => {
    if (!open || editing) return

    const changedKeys = Object.keys(changedValues)
    if (changedKeys.length === 0) return

    crud.form.fields.forEach((field) => {
      const targetKey = field.key
      const sources = field.prepopulateFrom || []
      if (sources.length === 0) return
      if (dataForm.isFieldTouched(targetKey)) return
      if (!sources.some((source) => changedKeys.includes(source))) return

      const separator = field.prepopulateSeparator || '-'
      const nextValue = sources
        .map((source) => slugifyValue(allValues[source], separator))
        .filter((item) => item.length > 0)
        .join(separator)

      dataForm.setFieldValue(targetKey, nextValue)
    })
  }

  const handleTableChange = (pagination: TablePaginationConfig) => {
    applyQuery({
      ...query,
      page: pagination.current || query.page || 1,
      perPage: pagination.pageSize || query.perPage || crud.pagination.perPage,
    })
  }

  const formFieldByKey = useMemo(() => {
    const map = new Map<string, CrudFormField>()
    crud.form.fields.forEach((field) => map.set(field.key, field))
    return map
  }, [crud.form.fields])

  const saveInlineCell = useCallback((record: CrudRecord, field: CrudFormField, rawValue: unknown) => {
    if (!crud.permissions.canUpdate) return

    const cellKey = editableCellKey(record.id, field.key)
    const nextValue = normalizeEditableValue(field, rawValue)
    const currentValue = normalizeEditableValue(field, record[field.key])

    if (editableValuesEqual(nextValue, currentValue)) return

    setInlineCellSaving((prev) => ({ ...prev, [cellKey]: true }))

    router.patch(
      `${crud.basePath}/${record.id}`,
      { [crud.paramKey]: { [field.key]: nextValue as FormDataConvertible } },
      {
        preserveScroll: true,
        preserveState: true,
        onSuccess: () => {
          message.success(`${field.label}已更新`)
        },
        onFinish: () =>
          setInlineCellSaving((prev) => {
            const next = { ...prev }
            delete next[cellKey]
            return next
          }),
      },
    )
  }, [crud.basePath, crud.paramKey, crud.permissions.canUpdate, message])

  const selectedBulkAction = useMemo(
    () => crud.bulk.actions.find((item) => item.key === bulkActionKey) || null,
    [bulkActionKey, crud.bulk.actions],
  )

  const executeBulk = () => {
    if (!selectedBulkAction || selectedRowKeys.length === 0) return

    const run = () =>
      router.post(
        `${crud.basePath}/bulk`,
        { action_key: selectedBulkAction.key, ids: selectedRowKeys },
        {
          preserveScroll: true,
          onSuccess: () => setSelectedRowKeys([]),
        },
      )

    if (selectedBulkAction.requiresConfirm) {
      modal.confirm({
        title: `确认执行「${selectedBulkAction.label}」`,
        content: `将对 ${selectedRowKeys.length} 条记录执行该操作。`,
        okText: '确认',
        cancelText: '取消',
        okButtonProps: selectedBulkAction.kind === 'destroy' ? { danger: true } : undefined,
        onOk: run,
      })
      return
    }

    run()
  }

  const exportCsv = () => {
    if (!crud.export.enabled) return

    const queryParams = new URLSearchParams()
    if (query.q) queryParams.set('q', query.q)
    queryParams.set('sort_by', query.sortBy)
    queryParams.set('sort_direction', query.sortDirection)

    Object.entries(normalizeFilters(query.filters || {})).forEach(([key, value]) => {
      if (Array.isArray(value)) {
        value.forEach((item) => queryParams.append(`filters[${key}][]`, String(item)))
      } else {
        queryParams.append(`filters[${key}]`, String(value))
      }
    })

    const url = queryParams.toString() ? `${crud.export.path}?${queryParams.toString()}` : crud.export.path
    window.open(url, '_blank')
  }

  const openAuditPanel = (recordId?: number | string) => {
    setAuditTargetId(recordId ?? null)
    setAuditOpen(true)
  }

  const auditRecords = useMemo(() => {
    if (auditTargetId === null) return crud.audit.records
    return crud.audit.records.filter((item) => String(item.auditableId) === String(auditTargetId))
  }, [auditTargetId, crud.audit.records])

  const columns: ColumnsType<CrudRecord> = useMemo(() => {
    const baseColumns = crud.table.columns.map((column) => ({
      title: column.label,
      dataIndex: column.key,
      key: column.key,
      width: column.width,
      ellipsis: column.ellipsis ?? true,
      render: (value: unknown, record: CrudRecord) => {
        if (!column.editable || !crud.permissions.canUpdate) {
          return formatCellValue(value, column.type)
        }

        const field = formFieldByKey.get(column.key)
        if (!field) return formatCellValue(value, column.type)

        const cellKey = editableCellKey(record.id, column.key)
        const pending = Boolean(inlineCellSaving[cellKey])
        const currentValue = inlineCellValues[cellKey] ?? (record[column.key] as FormValue | undefined)

        if (field.type === 'boolean') {
          return (
            <Switch
              checked={Boolean(currentValue)}
              disabled={pending}
              onChange={(checked) => {
                setInlineCellValues((prev) => ({ ...prev, [cellKey]: checked }))
                saveInlineCell(record, field, checked)
              }}
            />
          )
        }

        if (field.type === 'select') {
          return (
            <Select
              allowClear={!field.required}
              disabled={pending}
              loading={pending}
              options={field.options}
              placeholder={`设置${field.label}`}
              style={{ minWidth: 120, width: '100%' }}
              value={(currentValue as string | number | boolean | null | undefined) ?? undefined}
              onChange={(next) => {
                setInlineCellValues((prev) => ({ ...prev, [cellKey]: next as FormValue | undefined }))
                saveInlineCell(record, field, next)
              }}
            />
          )
        }

        if (field.type === 'number') {
          return (
            <Input
              disabled={pending}
              size="small"
              type="number"
              value={currentValue === null || currentValue === undefined ? '' : String(currentValue)}
              onBlur={(event) => saveInlineCell(record, field, event.currentTarget.value)}
              onChange={(event) =>
                setInlineCellValues((prev) => ({ ...prev, [cellKey]: event.currentTarget.value as FormValue }))
              }
            />
          )
        }

        if (field.type === 'text') {
          return (
            <Input
              disabled={pending}
              size="small"
              value={currentValue === null || currentValue === undefined ? '' : String(currentValue)}
              onBlur={(event) => saveInlineCell(record, field, event.currentTarget.value)}
              onChange={(event) =>
                setInlineCellValues((prev) => ({ ...prev, [cellKey]: event.currentTarget.value as FormValue }))
              }
            />
          )
        }

        return formatCellValue(value, column.type)
      },
    }))

    const actionColumn = {
      title: '操作',
      key: 'actions',
      width: 230,
      align: 'right' as const,
      render: (_: unknown, record: CrudRecord) => (
        <Space>
          {crud.permissions.canUpdate && <Button icon={<EditOutlined />} onClick={() => openEdit(record)} />}
          {crud.permissions.canDestroy && (
            <Popconfirm
              title="确认删除"
              description="此操作不可撤销。"
              onConfirm={() => router.delete(`${crud.basePath}/${record.id}`, { preserveScroll: true })}
            >
              <Button danger icon={<DeleteOutlined />} />
            </Popconfirm>
          )}
          {crud.audit.enabled && (
            <Tooltip title="查看此记录审计日志">
              <Button icon={<FileSearchOutlined />} onClick={() => openAuditPanel(record.id)} />
            </Tooltip>
          )}
        </Space>
      ),
    }

    if (!crud.permissions.canUpdate && !crud.permissions.canDestroy && !crud.audit.enabled) return baseColumns
    return [...baseColumns, actionColumn]
  }, [
    crud.audit.enabled,
    crud.permissions.canDestroy,
    crud.permissions.canUpdate,
    crud.table.columns,
    formFieldByKey,
    inlineCellSaving,
    inlineCellValues,
    saveInlineCell,
  ])

  return (
    <div className="page-stack">
      {contextHolder}
      <Head title={crud.page.title} />

      <div className="toolbar">
        <div className="toolbar-copy">
          <Typography.Title level={2}>{crud.page.title}</Typography.Title>
          <Typography.Paragraph>{crud.page.subtitle}</Typography.Paragraph>
        </div>
        <Space>
          {crud.export.enabled && (
            <Button icon={<DownloadOutlined />} onClick={exportCsv}>
              导出 CSV
            </Button>
          )}
          {crud.audit.enabled && (
            <Button icon={<FileSearchOutlined />} onClick={() => openAuditPanel()}>
              审计日志
            </Button>
          )}
          {crud.permissions.canCreate && (
            <Button icon={<PlusOutlined />} onClick={openCreate} type="primary">
              新建
            </Button>
          )}
        </Space>
      </div>

      <div className="admin-panel">
        <div className="admin-panel-body">
          <Form form={queryForm} layout="inline" onFinish={submitQuery}>
            {crud.search.enabled && (
              <Form.Item name="q" style={{ minWidth: 260 }}>
                <Input allowClear placeholder={crud.search.placeholder} prefix={<SearchOutlined />} />
              </Form.Item>
            )}

            {crud.filters.map((filter) => (
              <Form.Item key={filter.key} name={['filters', filter.key]}>
                {filter.type === 'text' ? (
                  <Input allowClear placeholder={filter.label} style={{ minWidth: 160 }} />
                ) : filter.type === 'date_range' ? (
                  <DatePicker.RangePicker allowClear style={{ minWidth: 240 }} />
                ) : (
                  <Select
                    allowClear
                    mode={filter.multiple ? 'multiple' : undefined}
                    options={filter.options}
                    placeholder={filter.label}
                    style={{ minWidth: 160 }}
                  />
                )}
              </Form.Item>
            ))}

            <Form.Item name="sortBy" initialValue={crud.query.sortBy}>
              <Select options={crud.sorts.map((item) => ({ label: item.label, value: item.key }))} style={{ minWidth: 150 }} />
            </Form.Item>
            <Form.Item name="sortDirection" initialValue={crud.query.sortDirection}>
              <Select
                options={[
                  { label: '升序', value: 'asc' },
                  { label: '降序', value: 'desc' },
                ]}
                style={{ width: 110 }}
              />
            </Form.Item>

            <Form.Item>
              <Space>
                <Button htmlType="submit" type="primary">
                  查询
                </Button>
                <Button icon={<ReloadOutlined />} onClick={resetQuery}>
                  重置
                </Button>
              </Space>
            </Form.Item>
          </Form>
        </div>
      </div>

      <div className="admin-panel">
        {crud.bulk.enabled && (
          <div className="admin-panel-header">
            <Space wrap>
              <Select
                options={crud.bulk.actions.map((item) => ({ label: item.label, value: item.key }))}
                placeholder="选择批量操作"
                style={{ minWidth: 180 }}
                value={selectedBulkAction?.key}
                onChange={(value) => setBulkActionKey(value)}
              />
              <Button
                danger={selectedBulkAction?.kind === 'destroy'}
                disabled={!selectedBulkAction || selectedRowKeys.length === 0}
                type="primary"
                onClick={executeBulk}
              >
                执行
              </Button>
              <Typography.Text type="secondary">已选 {selectedRowKeys.length} 项</Typography.Text>
            </Space>
          </div>
        )}
        <Table
          columns={columns}
          dataSource={crud.records}
          pagination={{
            current: crud.pagination.page,
            pageSize: crud.pagination.perPage,
            total: crud.pagination.total,
            showSizeChanger: true,
            pageSizeOptions: crud.pagination.perPageOptions.map((item) => String(item)),
            showTotal: (total) => `共 ${total} 条`,
          }}
          rowKey="id"
          rowSelection={
            crud.bulk.enabled
              ? {
                  selectedRowKeys,
                  onChange: (keys) =>
                    setSelectedRowKeys(
                      keys.map((key) => {
                        if (typeof key === 'number' || typeof key === 'string') return key
                        return String(key)
                      }),
                    ),
                }
              : undefined
          }
          onChange={handleTableChange}
        />
      </div>

      <Modal
        confirmLoading={saving}
        destroyOnHidden
        forceRender
        onCancel={() => setOpen(false)}
        onOk={() => dataForm.submit()}
        open={open}
        title={editing ? '编辑记录' : '新建记录'}
        width={680}
      >
        <Form form={dataForm} layout="vertical" onFinish={submitData} onValuesChange={onDataFormValuesChange}>
          {crud.form.fields.map((field) => (
            <Form.Item
              key={field.key}
              extra={field.helpText}
              label={field.label}
              name={field.key}
              rules={field.required ? [{ required: true, message: requiredMessage(field) }] : []}
              valuePropName={field.type === 'boolean' ? 'checked' : 'value'}
            >
              {(() => {
                const readonly =
                  Boolean(field.readOnly) ||
                  Boolean(!editing && field.readOnlyOnCreate) ||
                  Boolean(editing && field.disabledOnEdit)

                if (field.type === 'textarea') {
                  return <Input.TextArea disabled={readonly} placeholder={field.placeholder} rows={3} />
                }
                if (field.type === 'number') {
                  return <Input disabled={readonly} placeholder={field.placeholder} type="number" />
                }
                if (field.type === 'select') {
                  return (
                    <Select
                      disabled={readonly}
                      mode={field.multiple ? 'multiple' : undefined}
                      options={field.options}
                      placeholder={field.placeholder || `请选择${field.label}`}
                    />
                  )
                }
                if (field.type === 'inline') {
                  return (
                    <Select
                      disabled={readonly}
                      mode={field.multiple === false ? undefined : 'multiple'}
                      options={field.options}
                      placeholder={field.placeholder || `请选择${field.label}`}
                    />
                  )
                }
                if (field.type === 'boolean') {
                  return <Switch disabled={readonly} />
                }

                return <Input disabled={readonly} placeholder={field.placeholder} />
              })()}
            </Form.Item>
          ))}
        </Form>
      </Modal>

      <Drawer
        destroyOnClose
        open={auditOpen}
        title={auditTargetId === null ? '审计日志' : `审计日志（记录 #${auditTargetId}）`}
        width={880}
        onClose={() => setAuditOpen(false)}
      >
        <Table<CrudAuditLog>
          columns={[
            {
              title: '时间',
              dataIndex: 'createdAt',
              key: 'createdAt',
              width: 180,
              render: (value: string) => new Date(value).toLocaleString(),
            },
            {
              title: '动作',
              dataIndex: 'action',
              key: 'action',
              width: 100,
              render: (value: string) => formatAuditAction(value),
            },
            {
              title: '记录 ID',
              dataIndex: 'auditableId',
              key: 'auditableId',
              width: 90,
              render: (value: number | string | null) => value ?? '-',
            },
            {
              title: '操作人',
              key: 'actor',
              width: 170,
              render: (_: unknown, row: CrudAuditLog) => row.actor?.name || row.actor?.username || row.actor?.email || '-',
            },
            {
              title: '变更字段',
              key: 'changes',
              render: (_: unknown, row: CrudAuditLog) => formatAuditChanges(row.auditedChanges || {}),
            },
          ]}
          dataSource={auditRecords}
          pagination={{ pageSize: 10, showSizeChanger: false }}
          rowKey="id"
          size="small"
        />
      </Drawer>
    </div>
  )
}

CrudResourcePage.layout = (page: ReactNode) => {
  const element = page as ReactElement<CrudProps>
  const title = element.props?.crud?.page?.title || '通用 CRUD'
  return <AdminLayout title={title}>{page}</AdminLayout>
}

export default CrudResourcePage
