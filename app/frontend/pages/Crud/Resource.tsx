import {
  DeleteOutlined,
  DownloadOutlined,
  EditOutlined,
  FileSearchOutlined,
  InboxOutlined,
  ImportOutlined,
  PlusOutlined,
  ReloadOutlined,
  RollbackOutlined,
  SearchOutlined,
} from '@ant-design/icons'
import type { FormDataConvertible } from '@inertiajs/core'
import { Head, router } from '@inertiajs/react'
import {
  App,
  Button,
  Checkbox,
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
  Tabs,
  Tag,
  Tooltip,
  Typography,
  Upload,
} from 'antd'
import type { ColumnsType } from 'antd/es/table'
import type { TablePaginationConfig } from 'antd/es/table/interface'
import dayjs from 'dayjs'
import type { Dayjs } from 'dayjs'
import type { ReactElement, ReactNode } from 'react'
import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import AdminLayout from '../../components/AdminLayout'
import type { PageWithLayout } from '../../types/page'

type CrudOption = {
  label: string
  value: string | number | boolean
}

type CrudImportColumn = {
  key: string
  label: string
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
  type: 'text' | 'textarea' | 'number' | 'boolean' | 'select' | 'datetime' | 'inline' | 'permission_matrix'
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
  permissionMatrix?: CrudPermissionMatrix
  relation?: CrudRelationConfig
  span?: number
}

type CrudRelationConfig = {
  remoteSearch?: boolean
  path?: string
}

type CrudPermissionMatrixPermission = {
  id: number
  key: string
  name: string
}

type CrudPermissionMatrixResource = {
  key: string
  label: string
  permissions: Record<string, CrudPermissionMatrixPermission>
}

type CrudPermissionMatrix = {
  actions: string[]
  resources: CrudPermissionMatrixResource[]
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
  trash?: boolean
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
  kind: 'update' | 'destroy' | 'custom' | 'restore' | 'purge'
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
  restorable?: boolean
  restorePath?: string
  createdAt: string
}

type CrudInlineFormset = {
  key: string
  association: string
  label: string
  addLabel: string
  allowDestroy: boolean
  fields: CrudFormField[]
}

type CrudFormLayoutSection = {
  key: string
  title?: string
  description?: string
  columns: number
  fields: string[]
  inlines: string[]
}

type CrudFormLayout = {
  type: 'sections' | 'tabs'
  sections: CrudFormLayoutSection[]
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
      canRestore?: boolean
      canPurge?: boolean
    }
    recycleBin: {
      enabled: boolean
      inTrash: boolean
      activePath: string
      trashPath: string
      deletedCount: number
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
    import: {
      enabled: boolean
      path: string
      maxRows: number
      columns: CrudImportColumn[]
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
      layout: CrudFormLayout
      inlines: CrudInlineFormset[]
    }
    records: CrudRecord[]
  }
}

type FormPrimitive = string | number | boolean | null
type InlineFormRow = Record<string, unknown>
type FormValue = FormPrimitive | FormPrimitive[] | InlineFormRow[]
type FormValues = Record<string, unknown>
type QueryFormFilters = Record<string, unknown>
type QuerySubmitValues = { q?: string; filters?: QueryFormFilters; sortBy?: string; sortDirection?: 'asc' | 'desc' }
type SelectFieldValue = FormPrimitive | FormPrimitive[]
const EMPTY_OPTIONS: CrudOption[] = []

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

function formatPermissionAction(action: string) {
  if (action === 'read') return '查看'
  if (action === 'create') return '新增'
  if (action === 'update') return '更新'
  if (action === 'destroy') return '删除'
  return action
}

function optionIdentity(value: CrudOption['value']) {
  return `${typeof value}:${String(value)}`
}

function mergeOptions(...groups: Array<CrudOption[] | undefined>) {
  const map = new Map<string, CrudOption>()

  groups.forEach((group) => {
    ;(group || []).forEach((option) => {
      map.set(optionIdentity(option.value), option)
    })
  })

  return Array.from(map.values())
}

type RemoteSelectControlProps = {
  disabled?: boolean
  field: CrudFormField
  value?: SelectFieldValue
  onChange?: (value: SelectFieldValue) => void
}

function RemoteSelectControl({ disabled, field, value, onChange }: RemoteSelectControlProps) {
  const baseOptions = field.options || EMPTY_OPTIONS
  const path = field.relation?.path
  const requestRef = useRef(0)
  const [searchText, setSearchText] = useState('')
  const [loading, setLoading] = useState(false)
  const [options, setOptions] = useState<CrudOption[]>(baseOptions)

  const loadOptions = useCallback(async (queryText: string) => {
    if (!path) return

    const requestId = requestRef.current + 1
    requestRef.current = requestId
    setLoading(true)

    try {
      const url = new URL(path, window.location.origin)
      if (queryText.trim()) url.searchParams.set('q', queryText.trim())

      const response = await fetch(url.toString(), {
        headers: { Accept: 'application/json' },
        credentials: 'same-origin',
      })
      if (!response.ok) return

      const payload = (await response.json()) as { options?: CrudOption[] }
      if (requestId !== requestRef.current) return

      setOptions(mergeOptions(baseOptions, payload.options || []))
    } finally {
      if (requestId === requestRef.current) setLoading(false)
    }
  }, [baseOptions, path])

  useEffect(() => {
    setOptions(baseOptions)
  }, [baseOptions])

  useEffect(() => {
    if (!path) return undefined

    const timer = window.setTimeout(() => {
      void loadOptions(searchText)
    }, 250)

    return () => window.clearTimeout(timer)
  }, [loadOptions, path, searchText])

  return (
    <Select
      allowClear={!field.required}
      disabled={disabled}
      filterOption={false}
      loading={loading}
      mode={field.multiple ? 'multiple' : undefined}
      options={options}
      placeholder={field.placeholder || `请选择${field.label}`}
      showSearch
      value={value === null ? undefined : value}
      onChange={(nextValue) => onChange?.((nextValue ?? null) as SelectFieldValue)}
      onSearch={setSearchText}
    />
  )
}

type PermissionMatrixControlProps = {
  disabled?: boolean
  matrix?: CrudPermissionMatrix
  value?: Array<string | number>
  onChange?: (value: Array<string | number>) => void
}

function PermissionMatrixControl({ disabled, matrix, value = [], onChange }: PermissionMatrixControlProps) {
  const selected = new Set(value.map((item) => String(item)))
  const resources = matrix?.resources || []
  const actions = matrix?.actions || []

  const emit = (nextSelected: Set<string>) => {
    onChange?.(Array.from(nextSelected).map((item) => Number(item)))
  }

  const togglePermission = (permissionId: number, checked: boolean) => {
    const next = new Set(selected)
    const key = String(permissionId)
    if (checked) next.add(key)
    else next.delete(key)
    emit(next)
  }

  const toggleResource = (resource: CrudPermissionMatrixResource, checked: boolean) => {
    const next = new Set(selected)
    Object.values(resource.permissions).forEach((permission) => {
      const key = String(permission.id)
      if (checked) next.add(key)
      else next.delete(key)
    })
    emit(next)
  }

  const toggleAction = (action: string, checked: boolean) => {
    const next = new Set(selected)
    resources.forEach((resource) => {
      const permission = resource.permissions[action]
      if (!permission) return
      const key = String(permission.id)
      if (checked) next.add(key)
      else next.delete(key)
    })
    emit(next)
  }

  const actionPermissionIds = (action: string) =>
    resources.map((resource) => resource.permissions[action]?.id).filter((id): id is number => typeof id === 'number')

  if (resources.length === 0 || actions.length === 0) {
    return <Typography.Text type="secondary">暂无权限定义</Typography.Text>
  }

  return (
    <div className="permission-matrix">
      <div className="permission-matrix-row permission-matrix-head" style={{ gridTemplateColumns: `minmax(160px, 1.2fr) repeat(${actions.length}, minmax(92px, 1fr))` }}>
        <div>资源</div>
        {actions.map((action) => {
          const ids = actionPermissionIds(action)
          const checkedCount = ids.filter((id) => selected.has(String(id))).length
          return (
            <Checkbox
              key={action}
              checked={ids.length > 0 && checkedCount === ids.length}
              disabled={disabled || ids.length === 0}
              indeterminate={checkedCount > 0 && checkedCount < ids.length}
              onChange={(event) => toggleAction(action, event.target.checked)}
            >
              {formatPermissionAction(action)}
            </Checkbox>
          )
        })}
      </div>
      {resources.map((resource) => {
        const ids = Object.values(resource.permissions).map((permission) => permission.id)
        const checkedCount = ids.filter((id) => selected.has(String(id))).length

        return (
          <div key={resource.key} className="permission-matrix-row" style={{ gridTemplateColumns: `minmax(160px, 1.2fr) repeat(${actions.length}, minmax(92px, 1fr))` }}>
            <Checkbox
              checked={ids.length > 0 && checkedCount === ids.length}
              disabled={disabled || ids.length === 0}
              indeterminate={checkedCount > 0 && checkedCount < ids.length}
              onChange={(event) => toggleResource(resource, event.target.checked)}
            >
              {resource.label}
            </Checkbox>
            {actions.map((action) => {
              const permission = resource.permissions[action]
              return permission ? (
                <Tooltip key={action} title={permission.key}>
                  <Checkbox
                    checked={selected.has(String(permission.id))}
                    disabled={disabled}
                    onChange={(event) => togglePermission(permission.id, event.target.checked)}
                  >
                    {permission.name}
                  </Checkbox>
                </Tooltip>
              ) : (
                <span key={action} className="permission-matrix-empty">-</span>
              )
            })}
          </div>
        )
      })}
    </div>
  )
}

function formatAuditAction(action: string) {
  if (action === 'create') return '创建'
  if (action === 'update') return '更新'
  if (action === 'destroy') return '删除'
  if (action === 'restore') return '恢复'
  if (action === 'purge') return '永久删除'
  return action
}

function formatAuditChanges(changes: Record<string, unknown>) {
  const keys = Object.keys(changes || {})
  if (keys.length === 0) return '-'
  if (keys.length <= 3) return keys.join(', ')
  return `${keys.slice(0, 3).join(', ')} +${keys.length - 3}`
}

function formatAuditValue(value: unknown) {
  if (value === null || value === undefined || value === '') return '-'
  if (typeof value === 'string' || typeof value === 'number' || typeof value === 'boolean') return String(value)
  return JSON.stringify(value)
}

function auditChangeRows(changes: Record<string, unknown>) {
  return Object.entries(changes || {}).map(([key, value]) => {
    const pair = Array.isArray(value) ? value : [undefined, value]
    return {
      key,
      field: key,
      before: formatAuditValue(pair[0]),
      after: formatAuditValue(pair[1]),
    }
  })
}

function renderFormControl(field: CrudFormField, readonly: boolean) {
  if (field.type === 'permission_matrix') {
    return <PermissionMatrixControl disabled={readonly} matrix={field.permissionMatrix} />
  }
  if (field.type === 'textarea') {
    return <Input.TextArea disabled={readonly} placeholder={field.placeholder} rows={3} />
  }
  if (field.type === 'number') {
    return <Input disabled={readonly} placeholder={field.placeholder} type="number" />
  }
  if (field.type === 'select' || field.type === 'inline') {
    if (field.relation?.remoteSearch && field.relation.path) {
      return <RemoteSelectControl disabled={readonly} field={field} />
    }

    return (
      <Select
        disabled={readonly}
        mode={field.multiple ? 'multiple' : undefined}
        options={field.options}
        placeholder={field.placeholder || `请选择${field.label}`}
      />
    )
  }
  if (field.type === 'boolean') {
    return <Switch disabled={readonly} />
  }

  return <Input disabled={readonly} placeholder={field.placeholder} />
}

const CrudResourcePage: PageWithLayout<CrudProps> = ({ crud }) => {
  const { message } = App.useApp()
  const [queryForm] = Form.useForm()
  const [dataForm] = Form.useForm<FormValues>()
  const [modal, contextHolder] = Modal.useModal()
  const [open, setOpen] = useState(false)
  const [saving, setSaving] = useState(false)
  const [importing, setImporting] = useState(false)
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
      trash: next.trash ? '1' : undefined,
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
      trash: query.trash,
    })
  }

  const openCreate = () => {
    if (crud.recycleBin.inTrash) return

    setEditing(null)
    const initialValues: FormValues = {}
    dataForm.resetFields()
    crud.form.fields.forEach((field) => {
      if (field.type === 'boolean') initialValues[field.key] = false
      if (field.multiple || field.type === 'inline') initialValues[field.key] = []
    })
    crud.form.inlines.forEach((inline) => {
      initialValues[inline.key] = []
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
    crud.form.inlines.forEach((inline) => {
      const currentValue = record[inline.key]
      values[inline.key] = Array.isArray(currentValue) ? currentValue : []
    })
    dataForm.setFieldsValue(values)
    setOpen(true)
  }

  const submitData = (values: FormValues) => {
    const payload: Record<string, FormDataConvertible> = {}
    Object.entries(values).forEach(([key, value]) => {
      payload[key] = value as unknown as FormDataConvertible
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

  const inlineByKey = useMemo(() => {
    const map = new Map<string, CrudInlineFormset>()
    crud.form.inlines.forEach((inline) => map.set(inline.key, inline))
    return map
  }, [crud.form.inlines])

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
        okButtonProps: selectedBulkAction.kind === 'destroy' || selectedBulkAction.kind === 'purge' ? { danger: true } : undefined,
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

  const importCsv = (file: File) => {
    if (!crud.import.enabled) return false

    router.post(
      crud.import.path,
      { file },
      {
        forceFormData: true,
        preserveScroll: true,
        onStart: () => setImporting(true),
        onFinish: () => setImporting(false),
      },
    )

    return false
  }

  const openAuditPanel = (recordId?: number | string) => {
    setAuditTargetId(recordId ?? null)
    setAuditOpen(true)
  }

  const auditRecords = useMemo(() => {
    if (auditTargetId === null) return crud.audit.records
    return crud.audit.records.filter((item) => String(item.auditableId) === String(auditTargetId))
  }, [auditTargetId, crud.audit.records])

  const restoreAuditLog = (row: CrudAuditLog) => {
    if (!row.restorePath) return

    modal.confirm({
      title: '确认回滚',
      content: '将把记录恢复到这条历史对应的状态。',
      okText: '回滚',
      cancelText: '取消',
      onOk: () => router.post(row.restorePath || '', {}, { preserveScroll: true }),
    })
  }

  const restoreRecord = (record: CrudRecord) => {
    router.post(`${crud.basePath}/${record.id}/restore`, {}, { preserveScroll: true })
  }

  const purgeRecord = (record: CrudRecord) => {
    modal.confirm({
      title: '确认永久删除',
      content: '此操作会从回收站彻底移除该记录。',
      okText: '永久删除',
      cancelText: '取消',
      okButtonProps: { danger: true },
      onOk: () => router.delete(`${crud.basePath}/${record.id}/purge`, { preserveScroll: true }),
    })
  }

  const goTrash = () => {
    router.get(crud.basePath, { trash: '1' }, { preserveScroll: true })
  }

  const goActive = () => {
    router.get(crud.basePath, {}, { preserveScroll: true })
  }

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
          if (field.relation?.remoteSearch && field.relation.path) {
            return (
              <RemoteSelectControl
                disabled={pending}
                field={field}
                value={(currentValue as SelectFieldValue | undefined) ?? undefined}
                onChange={(next) => {
                  setInlineCellValues((prev) => ({ ...prev, [cellKey]: next as FormValue | undefined }))
                  saveInlineCell(record, field, next)
                }}
              />
            )
          }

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
          {crud.recycleBin.inTrash ? (
            <>
              {crud.permissions.canRestore && (
                <Tooltip title="恢复">
                  <Button icon={<RollbackOutlined />} onClick={() => restoreRecord(record)} />
                </Tooltip>
              )}
              {crud.permissions.canPurge && (
                <Tooltip title="永久删除">
                  <Button danger icon={<DeleteOutlined />} onClick={() => purgeRecord(record)} />
                </Tooltip>
              )}
            </>
          ) : (
            <>
              {crud.permissions.canUpdate && <Button icon={<EditOutlined />} onClick={() => openEdit(record)} />}
              {crud.permissions.canDestroy && (
                <Popconfirm
                  title="确认删除"
                  description={crud.recycleBin.enabled ? '记录会进入回收站。' : '此操作不可撤销。'}
                  onConfirm={() => router.delete(`${crud.basePath}/${record.id}`, { preserveScroll: true })}
                >
                  <Button danger icon={<DeleteOutlined />} />
                </Popconfirm>
              )}
            </>
          )}
          {crud.audit.enabled && (
            <Tooltip title="查看此记录审计日志">
              <Button icon={<FileSearchOutlined />} onClick={() => openAuditPanel(record.id)} />
            </Tooltip>
          )}
        </Space>
      ),
    }

    if (
      !crud.permissions.canUpdate &&
      !crud.permissions.canDestroy &&
      !crud.permissions.canRestore &&
      !crud.permissions.canPurge &&
      !crud.audit.enabled
    ) return baseColumns
    return [...baseColumns, actionColumn]
  }, [
    crud.audit.enabled,
    crud.permissions.canDestroy,
    crud.permissions.canPurge,
    crud.permissions.canRestore,
    crud.permissions.canUpdate,
    crud.recycleBin.enabled,
    crud.recycleBin.inTrash,
    crud.table.columns,
    formFieldByKey,
    inlineCellSaving,
    inlineCellValues,
    modal,
    saveInlineCell,
  ])

  const renderDataFormField = (field: CrudFormField, columnsCount: number) => {
    const span = Math.min(Math.max(field.span || 1, 1), columnsCount)

    return (
      <Form.Item
        key={field.key}
        className="crud-form-field"
        extra={field.helpText}
        label={field.label}
        name={field.key}
        rules={field.required ? [{ required: true, message: requiredMessage(field) }] : []}
        style={{ gridColumn: `span ${span}` }}
        valuePropName={field.type === 'boolean' ? 'checked' : 'value'}
      >
        {renderFormControl(
          field,
          Boolean(field.readOnly) ||
            Boolean(!editing && field.readOnlyOnCreate) ||
            Boolean(editing && field.disabledOnEdit),
        )}
      </Form.Item>
    )
  }

  const renderInlineFormset = (inline: CrudInlineFormset) => (
    <Form.List key={inline.key} name={inline.key}>
      {(fields, { add, remove }) => (
        <div className="inline-formset">
          <div className="inline-formset-header">
            <Typography.Text strong>{inline.label}</Typography.Text>
            <Button icon={<PlusOutlined />} onClick={() => add({})}>
              {inline.addLabel}
            </Button>
          </div>
          {fields.length === 0 && <Typography.Text type="secondary">暂无关联记录</Typography.Text>}
          {fields.map(({ key, name, ...restField }) => (
            <div className="inline-formset-row" key={key}>
              <Form.Item {...restField} hidden name={[name, 'id']}>
                <Input />
              </Form.Item>
              {inline.fields.map((field) => (
                <Form.Item
                  key={field.key}
                  label={field.label}
                  name={[name, field.key]}
                  rules={field.required ? [{ required: true, message: requiredMessage(field) }] : []}
                  valuePropName={field.type === 'boolean' ? 'checked' : 'value'}
                >
                  {renderFormControl(field, false)}
                </Form.Item>
              ))}
              {inline.allowDestroy && (
                <Button danger icon={<DeleteOutlined />} onClick={() => remove(name)} />
              )}
            </div>
          ))}
        </div>
      )}
    </Form.List>
  )

  const renderFormSection = (section: CrudFormLayoutSection) => {
    const columnsCount = Math.min(Math.max(section.columns || 1, 1), 4)

    return (
      <div className="crud-form-section">
        {(section.title || section.description) && (
          <div className="crud-form-section-head">
            {section.title && <Typography.Text strong>{section.title}</Typography.Text>}
            {section.description && <Typography.Text type="secondary">{section.description}</Typography.Text>}
          </div>
        )}
        {section.fields.length > 0 && (
          <div className="crud-form-grid" style={{ gridTemplateColumns: `repeat(${columnsCount}, minmax(0, 1fr))` }}>
            {section.fields.map((fieldKey) => {
              const field = formFieldByKey.get(fieldKey)
              return field ? renderDataFormField(field, columnsCount) : null
            })}
          </div>
        )}
        {section.inlines.map((inlineKey) => {
          const inline = inlineByKey.get(inlineKey)
          return inline ? renderInlineFormset(inline) : null
        })}
      </div>
    )
  }

  const renderDataFormLayout = () => {
    const sections = crud.form.layout.sections
    if (crud.form.layout.type === 'tabs' && sections.length > 1) {
      return (
        <Tabs
          className="crud-form-tabs"
          items={sections.map((section) => ({
            key: section.key,
            label: section.title || section.key,
            children: renderFormSection(section),
          }))}
        />
      )
    }

    return sections.map((section) => <div key={section.key}>{renderFormSection(section)}</div>)
  }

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
          {crud.recycleBin.enabled && (
            crud.recycleBin.inTrash ? (
              <Button icon={<RollbackOutlined />} onClick={goActive}>
                返回列表
              </Button>
            ) : (
              <Button icon={<InboxOutlined />} onClick={goTrash}>
                回收站{crud.recycleBin.deletedCount > 0 ? ` ${crud.recycleBin.deletedCount}` : ''}
              </Button>
            )
          )}
          {crud.export.enabled && (
            <Button icon={<DownloadOutlined />} onClick={exportCsv}>
              导出 CSV
            </Button>
          )}
          {crud.import.enabled && !crud.recycleBin.inTrash && crud.permissions.canCreate && (
            <Upload accept=".csv,text/csv" beforeUpload={importCsv} maxCount={1} showUploadList={false}>
              <Button icon={<ImportOutlined />} loading={importing}>
                导入 CSV
              </Button>
            </Upload>
          )}
          {crud.audit.enabled && (
            <Button icon={<FileSearchOutlined />} onClick={() => openAuditPanel()}>
              审计日志
            </Button>
          )}
          {crud.permissions.canCreate && !crud.recycleBin.inTrash && (
            <Button icon={<PlusOutlined />} onClick={openCreate} type="primary">
              新建
            </Button>
          )}
        </Space>
      </div>

      <div className="admin-panel">
        <div className="admin-panel-body">
          <Form className="crud-query-form" form={queryForm} layout="inline" onFinish={submitQuery}>
            {crud.search.enabled && (
              <Form.Item className="crud-query-field crud-query-field-search" name="q">
                <Input allowClear placeholder={crud.search.placeholder} prefix={<SearchOutlined />} />
              </Form.Item>
            )}

            {crud.filters.map((filter) => (
              <Form.Item className="crud-query-field" key={filter.key} name={['filters', filter.key]}>
                {filter.type === 'text' ? (
                  <Input allowClear placeholder={filter.label} />
                ) : filter.type === 'date_range' ? (
                  <DatePicker.RangePicker allowClear />
                ) : (
                  <Select
                    allowClear
                    mode={filter.multiple ? 'multiple' : undefined}
                    options={filter.options}
                    placeholder={filter.label}
                  />
                )}
              </Form.Item>
            ))}

            <Form.Item className="crud-query-field" name="sortBy" initialValue={crud.query.sortBy}>
              <Select options={crud.sorts.map((item) => ({ label: item.label, value: item.key }))} />
            </Form.Item>
            <Form.Item className="crud-query-field crud-query-field-sort-direction" name="sortDirection" initialValue={crud.query.sortDirection}>
              <Select
                options={[
                  { label: '升序', value: 'asc' },
                  { label: '降序', value: 'desc' },
                ]}
              />
            </Form.Item>

            <Form.Item className="crud-query-actions">
              <Space className="crud-query-actions-inner">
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
                danger={selectedBulkAction?.kind === 'destroy' || selectedBulkAction?.kind === 'purge'}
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
        width={880}
      >
        <Form form={dataForm} layout="vertical" onFinish={submitData} onValuesChange={onDataFormValuesChange}>
          {renderDataFormLayout()}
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
            {
              title: '回滚',
              key: 'restore',
              width: 90,
              render: (_: unknown, row: CrudAuditLog) => (
                <Button
                  disabled={!row.restorable || !row.restorePath}
                  icon={<RollbackOutlined />}
                  onClick={() => restoreAuditLog(row)}
                />
              ),
            },
          ]}
          dataSource={auditRecords}
          expandable={{
            expandedRowRender: (row) => (
              <Table
                columns={[
                  { title: '字段', dataIndex: 'field', key: 'field', width: 180 },
                  { title: '之前', dataIndex: 'before', key: 'before', ellipsis: true },
                  { title: '之后', dataIndex: 'after', key: 'after', ellipsis: true },
                ]}
                dataSource={auditChangeRows(row.auditedChanges || {})}
                pagination={false}
                rowKey="key"
                size="small"
              />
            ),
          }}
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
