require "csv"
require "securerandom"

module AdminCrudResource
  extend ActiveSupport::Concern

  DEFAULT_IGNORED_COLUMNS = %w[id created_at updated_at password_digest].freeze
  DEFAULT_COMPONENT = "Crud/Resource".freeze
  DEFAULT_PER_PAGE = 20
  DEFAULT_MAX_PER_PAGE = 100
  DEFAULT_PER_PAGE_OPTIONS = [ 10, 20, 50, 100 ].freeze
  DEFAULT_AUDIT_LIMIT = 50
  DEFAULT_IMPORT_MAX_ROWS = 1_000

  included do
    class_attribute :crud_model_class, instance_accessor: false
    class_attribute :crud_controller_config, instance_accessor: false, default: {}
  end

  class_methods do
    def admin_crud_for(model_class = nil, **config)
      resolved_model = model_class || controller_name.classify.safe_constantize
      raise ArgumentError, "无法解析 CRUD 模型，请显式传入 model_class。" unless resolved_model

      self.crud_model_class = resolved_model
      self.crud_controller_config = config.deep_symbolize_keys
    end
  end

  def index
    authorize crud_model

    scope = apply_crud_search(base_crud_scope)
    scope = apply_crud_filters(scope)
    scope = apply_crud_sort(scope)
    total_count = scope.count
    paginated_scope, pagination = apply_crud_pagination(scope, total_count)

    render inertia: resolved_crud_config.fetch(:component, DEFAULT_COMPONENT), props: {
      crud: {
        page: resolved_page_config,
        query: current_query_state(pagination),
        pagination: pagination,
        basePath: request.path,
        paramKey: resolved_param_key,
        permissions: resolved_permissions,
        bulk: resolved_bulk_payload,
        export: resolved_export_payload,
        import: resolved_import_payload,
        audit: resolved_audit_payload,
        search: resolved_search_config,
        filters: resolved_filter_fields,
        sorts: resolved_sort_fields,
        table: resolved_table_payload,
        recycleBin: resolved_recycle_bin_payload,
        form: { fields: resolved_form_fields, layout: resolved_form_layout, inlines: resolved_inline_formsets },
        records: paginated_scope.map { |record| serialized_record(record) }
      }
    }
  end

  def create
    authorize crud_model

    record = crud_model.new(filtered_crud_params(:create))

    if record.save
      log_audit!(
        action: "create",
        auditable: record,
        audited_changes: record.saved_changes,
        metadata: { snapshotAfter: audited_snapshot(record) }
      )
      redirect_success(resolved_messages.fetch(:create))
    else
      redirect_failure(record.errors.full_messages.to_sentence)
    end
  end

  def update
    record = find_active_crud_record(params[:id])
    authorize record
    snapshot_before = audited_snapshot(record)

    if record.update(filtered_crud_params(:update, record: record))
      snapshot_after = audited_snapshot(record)
      log_audit!(
        action: "update",
        auditable: record,
        audited_changes: diff_snapshots(snapshot_before, snapshot_after),
        metadata: { snapshotBefore: snapshot_before, snapshotAfter: snapshot_after }
      )
      redirect_success(resolved_messages.fetch(:update))
    else
      redirect_failure(record.errors.full_messages.to_sentence)
    end
  end

  def destroy
    record = find_active_crud_record(params[:id])
    authorize record
    snapshot = audited_snapshot(record)

    if destroy_crud_record(record)
      log_audit!(
        action: "destroy",
        auditable: record,
        audited_changes: snapshot,
        metadata: { snapshotBefore: snapshot, softDelete: soft_delete_enabled? }
      )
      redirect_success(resolved_messages.fetch(:destroy))
    else
      redirect_failure(record.errors.full_messages.to_sentence)
    end
  end

  def restore
    record = find_deleted_crud_record(params[:id])
    authorize record, :update?
    snapshot_before = audited_snapshot(record)

    restore_soft_deleted_record!(record)
    snapshot_after = audited_snapshot(record)
    log_audit!(
      action: "restore",
      auditable: record,
      audited_changes: diff_snapshots(snapshot_before, snapshot_after),
      metadata: { snapshotBefore: snapshot_before, snapshotAfter: snapshot_after }
    )

    redirect_success("#{crud_model.model_name.human}已恢复")
  rescue ActiveRecord::RecordNotFound
    redirect_failure("未找到可恢复的记录。")
  rescue StandardError => e
    redirect_failure(e.message)
  end

  def purge
    record = find_deleted_crud_record(params[:id])
    authorize record, :destroy?
    snapshot = audited_snapshot(record)
    record.destroy!
    log_audit!(action: "purge", auditable: record, audited_changes: snapshot, metadata: { snapshotBefore: snapshot })

    redirect_success("#{crud_model.model_name.human}已永久删除")
  rescue ActiveRecord::RecordNotFound
    redirect_failure("未找到可永久删除的记录。")
  rescue StandardError => e
    redirect_failure(e.message)
  end

  def bulk
    authorize crud_model, :index?

    action_config = resolved_bulk_actions.find { |item| item.fetch(:key) == params[:action_key].to_s }
    return redirect_failure("不支持的批量操作。") unless action_config

    records = bulk_target_records
    processed_count = 0

    ActiveRecord::Base.transaction do
      if action_config.fetch(:kind) == "custom"
        processed_count = apply_custom_admin_action!(records, action_config)
      else
        records.each do |record|
          apply_bulk_action!(record, action_config)
          processed_count += 1
        end
      end
    end

    redirect_success(resolved_bulk_success_message(action_config, processed_count))
  rescue StandardError => e
    redirect_failure(e.message)
  end

  def audit_logs
    authorize crud_model, :index?

    render json: { records: resolved_audit_logs }
  rescue StandardError => e
    render json: { records: [], error: e.message }, status: :unprocessable_entity
  end

  def export
    authorize crud_model, :index?
    return head :not_found unless resolved_export_payload[:enabled]

    scope = apply_crud_search(base_crud_scope)
    scope = apply_crud_filters(scope)
    scope = apply_crud_sort(scope)
    scope = scope.limit(resolved_export_config.fetch(:maxRows))

    send_data(
      generated_export_csv(scope),
      type: "text/csv; charset=utf-8",
      disposition: "attachment",
      filename: resolved_export_config.fetch(:filename)
    )
  end

  def import
    authorize crud_model, :create?
    return head :not_found unless resolved_import_payload[:enabled]
    return redirect_failure("请选择要导入的 CSV 文件。") unless params[:file].present?

    result = import_csv_records(params[:file])
    message = "导入完成：成功 #{result.fetch(:created)} 条"
    message << "，失败 #{result.fetch(:failed)} 条" if result.fetch(:failed).positive?

    if result.fetch(:failed).positive?
      redirect_failure("#{message}。#{result.fetch(:errors).first}")
    else
      redirect_success(message)
    end
  rescue CSV::MalformedCSVError
    redirect_failure("CSV 文件格式不正确。")
  rescue StandardError => e
    redirect_failure(e.message)
  end

  def relation_options
    authorize crud_model, :index?

    relation_config = relation_config_for_field(params[:field])
    return render json: { options: [] } unless relation_config&.fetch(:remote_search)

    render json: { options: relation_option_records(relation_config, params[:q].to_s) }
  end

  def restore_audit_log
    authorize crud_model, :update?

    audit_log = AdminAuditLog.find_by!(
      id: params[:audit_log_id],
      auditable_type: crud_model.name
    )

    restored_record = restore_from_audit_log!(audit_log)
    redirect_success("已回滚到选中历史（记录 ##{restored_record.id}）")
  rescue ActiveRecord::RecordNotFound
    redirect_failure("未找到可回滚的审计记录。")
  rescue StandardError => e
    redirect_failure(e.message)
  end

  private

  def redirect_success(message)
    redirect_back fallback_location: crud_index_path, notice: message
  end

  def redirect_failure(message)
    redirect_back fallback_location: crud_index_path, alert: message
  end

  def crud_index_path
    url_for(action: :index)
  end

  def base_crud_scope
    return crud_model.all unless soft_delete_enabled?

    if trash_mode?
      crud_model.where.not(soft_delete_column => nil)
    else
      crud_model.where(soft_delete_column => nil)
    end
  end

  def active_crud_scope
    return crud_model.all unless soft_delete_enabled?

    crud_model.where(soft_delete_column => nil)
  end

  def deleted_crud_scope
    raise ActiveRecord::RecordNotFound unless soft_delete_enabled?

    crud_model.where.not(soft_delete_column => nil)
  end

  def find_active_crud_record(id)
    active_crud_scope.find(id)
  end

  def find_deleted_crud_record(id)
    deleted_crud_scope.find(id)
  end

  def destroy_crud_record(record)
    if soft_delete_enabled?
      soft_delete_record!(record)
      true
    else
      record.destroy
    end
  end

  def soft_delete_record!(record)
    record.update!(soft_delete_column => Time.current)
  end

  def restore_soft_deleted_record!(record)
    record.update!(soft_delete_column => nil)
  end

  def bulk_target_records
    ids = Array(params[:ids]).map(&:to_s).reject(&:blank?).uniq
    raise ArgumentError, "请至少选择一条记录。" if ids.empty?

    scope = trash_mode? ? deleted_crud_scope : active_crud_scope
    records = scope.where(crud_model.primary_key => ids).to_a
    raise ArgumentError, "未找到可操作记录。" if records.empty?

    records
  end

  def apply_bulk_action!(record, action_config)
    case action_config.fetch(:kind)
    when "destroy"
      authorize record, :destroy?
      snapshot = audited_snapshot(record)
      if soft_delete_enabled?
        soft_delete_record!(record)
      else
        record.destroy!
      end
      log_audit!(
        action: "destroy",
        auditable: record,
        audited_changes: snapshot,
        metadata: { bulkAction: action_config.fetch(:key), softDelete: soft_delete_enabled?, snapshotBefore: snapshot }
      )
    when "restore"
      authorize record, :update?
      snapshot_before = audited_snapshot(record)
      restore_soft_deleted_record!(record)
      snapshot_after = audited_snapshot(record)
      log_audit!(
        action: "restore",
        auditable: record,
        audited_changes: diff_snapshots(snapshot_before, snapshot_after),
        metadata: { bulkAction: action_config.fetch(:key), snapshotBefore: snapshot_before, snapshotAfter: snapshot_after }
      )
    when "purge"
      authorize record, :destroy?
      snapshot = audited_snapshot(record)
      record.destroy!
      log_audit!(
        action: "purge",
        auditable: record,
        audited_changes: snapshot,
        metadata: { bulkAction: action_config.fetch(:key), snapshotBefore: snapshot }
      )
    when "update"
      authorize record, :update?
      snapshot_before = audited_snapshot(record)
      record.update!(action_config.fetch(:changes))
      snapshot_after = audited_snapshot(record)
      log_audit!(
        action: "update",
        auditable: record,
        audited_changes: diff_snapshots(snapshot_before, snapshot_after),
        metadata: { bulkAction: action_config.fetch(:key), snapshotBefore: snapshot_before, snapshotAfter: snapshot_after }
      )
    else
      raise ArgumentError, "不支持的批量操作类型。"
    end
  end

  def apply_custom_admin_action!(records, action_config)
    permission_action = action_config.fetch(:permission)
    records.each { |record| authorize record, :"#{permission_action}?" }

    snapshots_before = records.index_with { |record| audited_snapshot(record) }
    result = run_custom_admin_action(records, action_config)
    records.each(&:reload)

    records.each do |record|
      snapshot_before = snapshots_before.fetch(record)
      snapshot_after = audited_snapshot(record)
      log_audit!(
        action: "admin_action.#{action_config.fetch(:key)}",
        auditable: record,
        audited_changes: diff_snapshots(snapshot_before, snapshot_after),
        metadata: {
          adminAction: action_config.fetch(:key),
          snapshotBefore: snapshot_before,
          snapshotAfter: snapshot_after
        }
      )
    end

    action_config[:successMessage] = result[:message] if result.is_a?(Hash) && result[:message].present?
    result.is_a?(Hash) && result[:count].present? ? result[:count].to_i : records.size
  end

  def run_custom_admin_action(records, action_config)
    handler = action_config.fetch(:handler)

    case handler
    when Proc
      instance_exec(records, action_config, &handler)
    else
      handler_name = handler.to_s
      if crud_model.respond_to?(handler_name)
        crud_model.public_send(handler_name, records: records, actor: current_user, context: self, action: action_config)
      elsif respond_to?(handler_name, true)
        send(handler_name, records, action_config)
      else
        raise ArgumentError, "未找到后台动作处理器：#{handler_name}"
      end
    end
  end

  def resolved_bulk_success_message(action_config, processed_count)
    action_config[:successMessage].presence || "批量操作已完成（#{processed_count} 条）"
  end

  def crud_model
    self.class.crud_model_class || raise("请在控制器中调用 admin_crud_for 配置模型。")
  end

  def resolved_crud_config
    model_config =
      if crud_model.respond_to?(:admin_crud_config)
        crud_model.admin_crud_config
      else
        {}
      end

    model_config.deep_merge(self.class.crud_controller_config || {})
  end

  def soft_delete_enabled?
    config = resolved_soft_delete_config
    config.fetch(:enabled) && crud_model.column_names.include?(config.fetch(:column))
  end

  def resolved_soft_delete_config
    raw_config = resolved_crud_config[:soft_delete]
    enabled =
      if raw_config.is_a?(Hash)
        raw_config.key?(:enabled) ? ActiveModel::Type::Boolean.new.cast(raw_config[:enabled]) : true
      else
        ActiveModel::Type::Boolean.new.cast(raw_config)
      end

    config = raw_config.is_a?(Hash) ? raw_config.deep_symbolize_keys : {}
    {
      enabled: enabled,
      column: (config[:column].presence || :deleted_at).to_s
    }
  end

  def soft_delete_column
    resolved_soft_delete_config.fetch(:column)
  end

  def trash_mode?
    ActiveModel::Type::Boolean.new.cast(params[:trash])
  end

  def resolved_page_config
    page_config = resolved_crud_config.fetch(:page, {})
    {
      title: page_config[:title].presence || "#{crud_model.model_name.human}管理",
      subtitle: page_config[:subtitle].presence || "通用 CRUD 页面（支持搜索、过滤、排序）"
    }
  end

  def resolved_messages
    messages = resolved_crud_config.fetch(:messages, {})
    model_label = crud_model.model_name.human

    {
      create: messages[:create].presence || "#{model_label}已创建",
      update: messages[:update].presence || "#{model_label}已更新",
      destroy: messages[:destroy].presence || "#{model_label}已删除"
    }
  end

  def resolved_permissions
    {
      canCreate: policy(crud_model).create?,
      canUpdate: policy(crud_model).update?,
      canDestroy: policy(crud_model).destroy?,
      canRestore: soft_delete_enabled? && policy(crud_model).update?,
      canPurge: soft_delete_enabled? && policy(crud_model).destroy?
    }
  end

  def resolved_recycle_bin_payload
    {
      enabled: soft_delete_enabled?,
      inTrash: trash_mode?,
      activePath: request.path,
      trashPath: "#{request.path}?trash=1",
      deletedCount: soft_delete_enabled? ? deleted_crud_scope.count : 0
    }
  end

  def resolved_bulk_payload
    {
      enabled: resolved_bulk_actions.any?,
      actions: resolved_bulk_actions.map do |action|
        {
          key: action.fetch(:key),
          label: action.fetch(:label),
          kind: action.fetch(:kind),
          requiresConfirm: action.fetch(:requiresConfirm)
        }
      end
    }
  end

  def resolved_export_payload
    config = resolved_export_config
    {
      enabled: config.fetch(:enabled),
      path: "#{request.path}/export",
      filename: config.fetch(:filename)
    }
  end

  def resolved_export_config
    config = resolved_crud_config.fetch(:export, {})
    enabled = config.key?(:enabled) ? ActiveModel::Type::Boolean.new.cast(config[:enabled]) : false
    max_rows = config[:max_rows].to_i
    max_rows = 10_000 if max_rows <= 0
    max_rows = [ max_rows, 100_000 ].min

    timestamp = Time.zone.now.strftime("%Y%m%d_%H%M%S")
    filename = config[:filename].presence || "#{crud_model.table_name}_#{timestamp}.csv"
    filename = "#{filename}.csv" unless filename.end_with?(".csv")

    {
      enabled: enabled,
      maxRows: max_rows,
      filename: filename,
      columns: resolved_export_columns(config[:columns])
    }
  end

  def resolved_import_payload
    config = resolved_import_config
    {
      enabled: config.fetch(:enabled),
      path: "#{request.path}/import",
      maxRows: config.fetch(:maxRows),
      columns: config.fetch(:columns)
    }
  end

  def resolved_import_config
    config = resolved_crud_config.fetch(:import, {})
    enabled = config.key?(:enabled) ? ActiveModel::Type::Boolean.new.cast(config[:enabled]) : false
    max_rows = config[:max_rows].to_i
    max_rows = DEFAULT_IMPORT_MAX_ROWS if max_rows <= 0

    {
      enabled: enabled,
      maxRows: [ max_rows, 20_000 ].min,
      columns: resolved_import_columns(config[:columns])
    }
  end

  def resolved_import_columns(raw_columns)
    allowed_keys = importable_field_keys
    configured_columns =
      if raw_columns.present?
        Array(raw_columns).filter_map do |item|
          config = item.is_a?(Hash) ? item.deep_symbolize_keys : { key: item }
          key = config[:key].to_s
          next if key.blank? || !allowed_keys.include?(key)

          { key: key, label: config[:label].presence || import_column_label(key) }
        end
      else
        allowed_keys.map { |key| { key: key, label: import_column_label(key) } }
      end

    configured_columns
  end

  def importable_field_keys
    permitted_scalar_keys = resolved_permit_fields.filter_map { |item| item.to_s unless item.is_a?(Hash) }
    form_field_map = resolved_form_fields.index_by { |field| field.fetch(:key).to_s }

    permitted_scalar_keys.select do |key|
      field = form_field_map[key]
      next false unless field
      next false if readonly_field_keys_for_context(:create).include?(key)
      next false if field[:multiple] || field[:type].to_s == "inline" || field[:type].to_s == "permission_matrix"

      crud_model.column_names.include?(key)
    end
  end

  def import_column_label(key)
    resolved_form_fields.find { |field| field.fetch(:key).to_s == key.to_s }&.fetch(:label) || key.to_s.humanize
  end

  def import_csv_records(uploaded_file)
    config = resolved_import_config
    columns = config.fetch(:columns)
    raise ArgumentError, "当前资源没有可导入字段。" if columns.empty?

    created = 0
    failed = 0
    errors = []

    CSV.foreach(uploaded_file.path, headers: true, encoding: "bom|utf-8").with_index(2) do |row, line_number|
      raise ArgumentError, "导入行数超过上限（#{config.fetch(:maxRows)} 行）。" if (created + failed) >= config.fetch(:maxRows)

      attrs = import_attrs_from_csv_row(row, columns)
      if attrs.values.all?(&:blank?)
        failed += 1
        errors << "第 #{line_number} 行为空。"
        next
      end

      record = crud_model.new(attrs)
      if record.save
        created += 1
        log_audit!(
          action: "import",
          auditable: record,
          audited_changes: record.saved_changes,
          metadata: { source: "csv_import", snapshotAfter: audited_snapshot(record) }
        )
      else
        failed += 1
        errors << "第 #{line_number} 行：#{record.errors.full_messages.to_sentence}"
      end
    end

    { created: created, failed: failed, errors: errors }
  end

  def import_attrs_from_csv_row(row, columns)
    columns.each_with_object({}) do |column, attrs|
      key = column.fetch(:key)
      raw_value = row[key] || row[column.fetch(:label)]
      next if raw_value.nil?

      attrs[key] = cast_import_value(key, raw_value)
    end
  end

  def cast_import_value(key, raw_value)
    column = crud_model.columns_hash[key]
    value = raw_value.to_s.strip
    return nil if value.blank?

    case column&.type
    when :boolean
      ActiveModel::Type::Boolean.new.cast(value)
    when :integer
      value.to_i
    when :float, :decimal
      value.to_f
    when :datetime, :time
      Time.zone.parse(value)
    when :date
      Date.parse(value)
    else
      value
    end
  rescue ArgumentError
    raw_value
  end

  def resolved_export_columns(raw_columns)
    if raw_columns.present?
      Array(raw_columns).filter_map do |item|
        if item.is_a?(Hash)
          config = item.deep_symbolize_keys
          key = config[:key].to_s
          next if key.blank?
          next unless export_column_available?(key)

          { key: key, label: config[:label].presence || key.humanize }
        else
          key = item.to_s
          next if key.blank?
          next unless export_column_available?(key)

          { key: key, label: key.humanize }
        end
      end
    else
      resolved_table_columns.map { |column| { key: column.fetch(:key), label: column.fetch(:label) } }
    end
  end

  def export_column_available?(key)
    crud_model.column_names.include?(key) || crud_model.method_defined?(key)
  end

  def generated_export_csv(scope)
    columns = resolved_export_config.fetch(:columns)

    CSV.generate(headers: true) do |csv|
      csv << columns.map { |column| column.fetch(:label) }
      scope.each do |record|
        csv << columns.map do |column|
          value =
            if record.respond_to?(column.fetch(:key))
              record.public_send(column.fetch(:key))
            end
          serialized = serialize_value(value)
          serialized.is_a?(Hash) || serialized.is_a?(Array) ? serialized.to_json : serialized
        end
      end
    end
  end

  def resolved_bulk_actions
    @resolved_bulk_actions ||=
      begin
        return trash_bulk_actions if trash_mode? && soft_delete_enabled?

        raw_actions = resolved_crud_config[:bulk_actions]
        return [] if raw_actions == false

        actions =
          if raw_actions.present?
            normalize_bulk_actions(raw_actions)
          else
            default_bulk_actions
          end
        actions += normalize_bulk_actions(resolved_crud_config[:admin_actions], default_kind: "custom")

        actions.select { |action| bulk_action_permitted?(action) }
      end
  end

  def default_bulk_actions
    [
      {
        key: "destroy",
        label: "批量删除",
        kind: "destroy",
        requiresConfirm: true
      }
    ]
  end

  def trash_bulk_actions
    [
      {
        key: "restore",
        label: "批量恢复",
        kind: "restore",
        requiresConfirm: false,
        successMessage: "批量恢复完成"
      },
      {
        key: "purge",
        label: "永久删除",
        kind: "purge",
        requiresConfirm: true,
        successMessage: "永久删除完成"
      }
    ].select { |action| bulk_action_permitted?(action) }
  end

  def normalize_bulk_actions(raw_actions, default_kind: "update")
    Array(raw_actions).filter_map do |item|
      config = item.to_h.deep_symbolize_keys
      key = config[:key].to_s
      next if key.blank?

      kind = config[:kind].to_s
      kind = default_kind if kind.blank?
      next unless %w[update destroy custom restore purge].include?(kind)

      changes =
        if kind == "update"
          (config[:changes] || {}).to_h.deep_symbolize_keys
        else
          {}
        end
      next if kind == "update" && changes.blank?
      handler = config[:handler] || config[:method]
      next if kind == "custom" && handler.blank?

      {
        key: key,
        label: config[:label].presence || key.humanize,
        kind: kind,
        requiresConfirm: config.key?(:requires_confirm) ? ActiveModel::Type::Boolean.new.cast(config[:requires_confirm]) : (kind == "destroy"),
        successMessage: config[:success_message],
        changes: changes,
        handler: handler,
        permission: (config[:permission].presence || :update).to_s
      }
    end
  end

  def bulk_action_permitted?(action)
    case action.fetch(:kind)
    when "destroy"
      policy(crud_model).destroy?
    when "restore"
      soft_delete_enabled? && policy(crud_model).update?
    when "purge"
      soft_delete_enabled? && policy(crud_model).destroy?
    when "update"
      policy(crud_model).update?
    when "custom"
      permission_action = action.fetch(:permission)
      policy(crud_model).public_send(:"#{permission_action}?")
    else
      false
    end
  end

  def resolved_param_key
    resolved_crud_config[:param_key].presence || crud_model.model_name.param_key
  end

  def resolved_permit_fields
    permit_fields = resolved_crud_config[:permit_fields]
    base_fields =
      if permit_fields.present?
        normalize_explicit_permit_fields(permit_fields)
      else
        resolved_form_fields.map do |field|
          key = field.fetch(:key).to_s
          permit_as_array_field?(key, field) ? { key.to_sym => [] } : key.to_sym
        end
      end

    (base_fields + resolved_inline_permit_fields).uniq
  end

  def normalize_explicit_permit_fields(permit_fields)
    Array(permit_fields).filter_map do |field|
      case field
      when Hash
        field.to_h.each_with_object([]) do |(key, value), items|
          key_symbol = key.to_sym
          if value.is_a?(Array) && value.empty?
            items << { key_symbol => [] }
          elsif nested_permit_value?(value)
            items << { key_symbol => normalize_nested_permit_value(value) }
          elsif value.to_s == "array" || permit_as_array_field?(key.to_s)
            items << { key_symbol => [] }
          else
            items << key_symbol
          end
        end
      else
        key = field.to_s
        next if key.blank?

        if permit_as_array_field?(key)
          { key.to_sym => [] }
        else
          key.to_sym
        end
      end
    end.flatten
  end

  def nested_permit_value?(value)
    value.is_a?(Array) && value.any?
  end

  def normalize_nested_permit_value(value)
    Array(value).filter_map do |item|
      case item
      when Hash
        item.to_h.transform_keys(&:to_sym)
      else
        key = item.to_s
        key.blank? ? nil : key.to_sym
      end
    end
  end

  def resolved_inline_permit_fields
    resolved_inline_formsets.map do |inline|
      { inline.fetch(:key).to_sym => inline.fetch(:permitFields).map(&:to_sym) }
    end
  end

  def permit_as_array_field?(key, field = nil)
    resolved_field = field || resolved_form_fields.find { |item| item[:key].to_s == key.to_s }
    return false unless resolved_field

    resolved_field[:multiple] || resolved_field[:type].to_s == "inline" || key.to_s.end_with?("_ids")
  end

  def crud_params
    params.require(resolved_param_key).permit(*resolved_permit_fields)
  end

  def filtered_crud_params(context, record: nil)
    attrs = crud_params.to_h
    attrs = normalize_inline_formset_params(attrs, record: record)
    readonly_keys = readonly_field_keys_for_context(context)
    attrs.except(*readonly_keys)
  end

  def normalize_inline_formset_params(attrs, record: nil)
    resolved_inline_formsets.each do |inline|
      key = inline.fetch(:key).to_s
      next unless attrs.key?(key)

      rows = Array(attrs[key]).map { |row| row.respond_to?(:to_h) ? row.to_h : row }.select { |row| row.is_a?(Hash) }
      rows = rows.reject { |row| inline_formset_blank_row?(row, inline) }
      attrs[key] = sync_inline_formset_rows(rows, inline, record)
    end

    attrs
  end

  def inline_formset_blank_row?(row, inline)
    inline.fetch(:fields).all? do |field|
      value = row[field.fetch(:key).to_s]
      value.blank?
    end
  end

  def sync_inline_formset_rows(rows, inline, record)
    return rows unless record&.persisted?
    return rows unless inline.fetch(:syncMissing)

    association = inline.fetch(:association)
    existing_ids = record.public_send(association).pluck(:id).map(&:to_s)
    submitted_ids = rows.filter_map { |row| row["id"].presence&.to_s }
    missing_ids = existing_ids - submitted_ids

    rows + missing_ids.map { |id| { "id" => id, "_destroy" => "1" } }
  end

  def readonly_field_keys_for_context(context)
    resolved_form_fields.each_with_object([]) do |field, keys|
      key = field[:key].to_s
      next if key.blank?

      readonly = field[:readOnly]
      readonly = true if context == :create && field[:readOnlyOnCreate]
      readonly = true if context == :update && field[:disabledOnEdit]
      keys << key if readonly
    end
  end

  def resolved_search_config
    config = resolved_crud_config.fetch(:search, {})
    {
      enabled: resolved_search_fields.any?,
      placeholder: config[:placeholder].presence || "输入关键词搜索"
    }
  end

  def resolved_search_fields
    @resolved_search_fields ||=
      Array(resolved_crud_config.dig(:search, :fields))
        .map(&:to_s)
        .select { |field| crud_model.column_names.include?(field) }
  end

  def apply_crud_search(scope)
    return scope if resolved_search_fields.empty?

    query = params[:q].to_s.strip
    return scope if query.blank?

    pattern = "%#{ActiveRecord::Base.sanitize_sql_like(query)}%"
    table_name = crud_model.table_name

    where_sql = resolved_search_fields.map do |field|
      "#{table_name}.#{crud_model.connection.quote_column_name(field)} LIKE :search"
    end.join(" OR ")

    scope.where(where_sql, search: pattern)
  end

  def resolved_filter_fields
    @resolved_filter_fields ||=
      Array(resolved_crud_config[:filter_fields]).filter_map do |raw_config|
        config = raw_config.to_h.deep_symbolize_keys
        key = config[:key].to_s
        next if key.blank? || !crud_model.column_names.include?(key)
        field_type = (config[:type].presence || infer_filter_type(key)).to_s

        {
          key: key,
          label: config[:label].presence || key.humanize,
          type: field_type,
          multiple: ActiveModel::Type::Boolean.new.cast(config[:multiple]),
          options: field_type == "date_range" ? [] : normalize_filter_options(config[:options], key)
        }
      end
  end

  def infer_filter_type(column_name)
    column = crud_model.columns_hash[column_name]
    return :boolean if column&.type == :boolean
    return :date_range if %i[datetime date time].include?(column&.type)

    :select
  end

  def normalize_filter_options(options_config, key)
    options =
      case options_config
      when Proc
        instance_exec(&options_config)
      when nil
        infer_filter_options(key)
      else
        options_config
      end

    Array(options).map do |item|
      if item.is_a?(Hash)
        value = item.key?(:value) ? item[:value] : item["value"]
        label = item.key?(:label) ? item[:label] : item["label"]
        {
          label: label.presence || value,
          value: value
        }
      else
        { label: item.to_s, value: item }
      end
    end
  end

  def infer_filter_options(key)
    return [ { label: "启用", value: true }, { label: "停用", value: false } ] if crud_model.columns_hash[key]&.type == :boolean

    active_crud_scope.distinct.order(key).limit(100).pluck(key).compact
  end

  def apply_crud_filters(scope)
    filters = normalized_filters_param
    return scope if filters.blank?

    resolved_filter_fields.each do |field_config|
      raw_value = filters[field_config.fetch(:key)]
      next if raw_value.blank?

      scope = apply_single_filter(scope, field_config, raw_value)
    end

    scope
  end

  def apply_single_filter(scope, field_config, raw_value)
    key = field_config.fetch(:key)
    column_type = crud_model.columns_hash[key]&.type

    if field_config.fetch(:type) == "date_range"
      return apply_date_range_filter(scope, key, raw_value, column_type)
    end

    if field_config.fetch(:multiple) && raw_value.is_a?(Array)
      normalized_values = raw_value.map { |value| cast_filter_value(value, column_type) }.compact
      return scope if normalized_values.empty?

      return scope.where(key => normalized_values)
    end

    if field_config.fetch(:type) == "text"
      pattern = "%#{ActiveRecord::Base.sanitize_sql_like(raw_value.to_s.strip)}%"
      return scope.where("#{crud_model.connection.quote_column_name(key)} LIKE ?", pattern)
    end

    scope.where(key => cast_filter_value(raw_value, column_type))
  end

  def apply_date_range_filter(scope, key, raw_value, column_type)
    values = Array(raw_value)
    from_value = parse_filter_time(values[0], :begin, column_type)
    to_value = parse_filter_time(values[1], :end, column_type)
    return scope if from_value.nil? && to_value.nil?

    quoted_column = crud_model.connection.quote_column_name(key)

    if from_value && to_value
      scope.where("#{quoted_column} BETWEEN ? AND ?", from_value, to_value)
    elsif from_value
      scope.where("#{quoted_column} >= ?", from_value)
    else
      scope.where("#{quoted_column} <= ?", to_value)
    end
  end

  def parse_filter_time(raw_value, boundary, column_type)
    value = raw_value.to_s.strip
    return nil if value.blank?

    case column_type
    when :date
      Date.iso8601(value)
    when :datetime, :time
      parsed = Time.zone.parse(value)
      return nil unless parsed

      date_only = value.match?(/\A\d{4}-\d{2}-\d{2}\z/)
      return parsed.beginning_of_day if date_only && boundary == :begin
      return parsed.end_of_day if date_only && boundary == :end

      parsed
    else
      value
    end
  rescue ArgumentError
    nil
  end

  def cast_filter_value(value, column_type)
    case column_type
    when :boolean
      ActiveModel::Type::Boolean.new.cast(value)
    when :integer
      value.to_i
    when :float, :decimal
      value.to_f
    else
      value
    end
  end

  def resolved_sort_fields
    explicit_sort_fields = Array(resolved_crud_config[:sort_fields])

    sort_fields =
      if explicit_sort_fields.present?
        explicit_sort_fields.filter_map do |item|
          if item.is_a?(Hash)
            config = item.deep_symbolize_keys
            key = config[:key].to_s
            next unless crud_model.column_names.include?(key)

            { key: key, label: config[:label].presence || key.humanize }
          else
            key = item.to_s
            next unless crud_model.column_names.include?(key)

            { key: key, label: key.humanize }
          end
        end
      else
        default_sort_fields
      end

    sort_fields.presence || [ { key: crud_model.primary_key, label: crud_model.primary_key.humanize } ]
  end

  def default_sort_fields
    preferred = %w[name key title email path created_at updated_at]
    available = preferred.select { |field| crud_model.column_names.include?(field) }
    available = [ crud_model.primary_key ] if available.empty?
    available.map { |field| { key: field, label: field.humanize } }
  end

  def apply_crud_sort(scope)
    sort_by = params[:sort_by].to_s
    allowed_sort_keys = resolved_sort_fields.map { |item| item.fetch(:key) }
    sort_by = resolved_default_sort.fetch(:key) unless allowed_sort_keys.include?(sort_by)

    direction = params[:sort_direction].to_s.downcase
    direction = resolved_default_sort.fetch(:direction) unless %w[asc desc].include?(direction)

    quoted_column = crud_model.connection.quote_column_name(sort_by)
    scope.order(Arel.sql("#{crud_model.table_name}.#{quoted_column} #{direction}"))
  end

  def resolved_default_sort
    config = resolved_crud_config.fetch(:default_sort, {})
    key = config[:key].to_s
    key = resolved_sort_fields.first.fetch(:key) if key.blank? || !crud_model.column_names.include?(key)

    direction = config[:direction].to_s.downcase
    direction = "asc" unless %w[asc desc].include?(direction)

    { key: key, direction: direction }
  end

  def current_query_state(pagination)
    {
      q: params[:q].to_s,
      filters: normalized_filters_param,
      sortBy: params[:sort_by].presence || resolved_default_sort.fetch(:key),
      sortDirection: params[:sort_direction].presence || resolved_default_sort.fetch(:direction),
      page: pagination.fetch(:page),
      perPage: pagination.fetch(:perPage),
      trash: trash_mode?
    }
  end

  def resolved_pagination_config
    config = resolved_crud_config.fetch(:pagination, {})
    per_page_options = Array(config[:per_page_options]).map(&:to_i).select(&:positive?)
    per_page_options = DEFAULT_PER_PAGE_OPTIONS if per_page_options.empty?

    max_per_page = config[:max_per_page].to_i
    max_per_page = DEFAULT_MAX_PER_PAGE if max_per_page <= 0

    per_page_options = per_page_options.select { |value| value <= max_per_page }
    per_page_options = [ [ DEFAULT_PER_PAGE, max_per_page ].min ] if per_page_options.empty?
    per_page_options = per_page_options.uniq.sort

    default_per_page = config[:default_per_page].to_i
    default_per_page = DEFAULT_PER_PAGE if default_per_page <= 0
    default_per_page = [ default_per_page, max_per_page ].min
    default_per_page = per_page_options.first unless per_page_options.include?(default_per_page)

    {
      defaultPerPage: default_per_page,
      maxPerPage: max_per_page,
      perPageOptions: per_page_options
    }
  end

  def apply_crud_pagination(scope, total_count)
    config = resolved_pagination_config
    requested_page = params[:page].to_i
    requested_page = 1 if requested_page <= 0

    requested_per_page = params[:per_page].to_i
    requested_per_page = config.fetch(:defaultPerPage) if requested_per_page <= 0
    per_page = [ requested_per_page, config.fetch(:maxPerPage) ].min

    total_pages = (total_count.to_f / per_page).ceil
    total_pages = 1 if total_pages <= 0

    page = [ requested_page, total_pages ].min
    offset = (page - 1) * per_page

    paginated_scope = scope.offset(offset).limit(per_page)
    pagination = {
      page: page,
      perPage: per_page,
      total: total_count,
      totalPages: total_pages,
      hasPrev: page > 1,
      hasNext: page < total_pages,
      perPageOptions: config.fetch(:perPageOptions)
    }

    [ paginated_scope, pagination ]
  end

  def resolved_table_columns
    explicit_columns = Array(resolved_crud_config.dig(:table, :columns))

    columns =
      if explicit_columns.present?
        explicit_columns.filter_map { |item| normalize_column_config(item) }
      else
        inferred_table_columns
      end

    columns = columns.presence || inferred_table_columns
    columns = columns.map { |column| trash_mode? ? column.merge(editable: false) : column }
    append_trash_table_columns(columns)
  end

  def append_trash_table_columns(columns)
    return columns unless trash_mode? && soft_delete_enabled?
    return columns if columns.any? { |column| column.fetch(:key) == soft_delete_column }

    columns + [
      {
        key: soft_delete_column,
        label: "删除时间",
        type: "datetime",
        width: 190,
        ellipsis: true,
        editable: false
      }
    ]
  end

  def resolved_table_payload
    {
      columns: resolved_table_columns
    }
  end

  def normalize_column_config(item)
    config = item.to_h.deep_symbolize_keys
    key = config[:key].to_s
    return unless table_column_allowed?(key, config)

    column = crud_model.columns_hash[key]
    {
      key: key,
      label: config[:label].presence || key.humanize,
      type: (config[:type].presence || infer_display_type(column)).to_s,
      width: config[:width],
      ellipsis: config.key?(:ellipsis) ? config[:ellipsis] : true,
      editable: resolved_list_editable_keys.include?(key)
    }.compact
  end

  def table_column_allowed?(key, config)
    return false if key.blank?
    return true if crud_model.column_names.include?(key)
    return false unless ActiveModel::Type::Boolean.new.cast(config[:virtual])

    crud_model.method_defined?(key)
  end

  def inferred_table_columns
    inferred_form_fields.first(6).map do |field|
      {
        key: field.fetch(:key),
        label: field.fetch(:label),
        type: field.fetch(:type),
        ellipsis: true,
        editable: resolved_list_editable_keys.include?(field.fetch(:key).to_s)
      }
    end
  end

  def resolved_list_editable_keys
    @resolved_list_editable_keys ||=
      begin
        if policy(crud_model).update?
          configured_list_editable_keys.select { |key| list_editable_field_allowed?(key) }.uniq
        else
          []
        end
      end
  end

  def configured_list_editable_keys
    keys = Array(resolved_crud_config.dig(:table, :list_editable)).map(&:to_s).reject(&:blank?)

    Array(resolved_crud_config.dig(:table, :columns)).each do |item|
      config = item.to_h.deep_symbolize_keys
      key = config[:key].to_s
      next if key.blank?
      next unless ActiveModel::Type::Boolean.new.cast(config[:editable])

      keys << key
    end

    keys.uniq
  end

  def list_editable_field_allowed?(key)
    field = resolved_form_fields.find { |item| item[:key].to_s == key.to_s }
    return false unless field
    return false if readonly_field_keys_for_context(:update).include?(key.to_s)
    return false if field[:multiple]
    return false unless resolved_updatable_field_keys.include?(key.to_s)

    %w[text number boolean select].include?(field[:type].to_s)
  end

  def resolved_updatable_field_keys
    @resolved_updatable_field_keys ||=
      resolved_permit_fields.each_with_object([]) do |item, keys|
        if item.is_a?(Hash)
          keys.concat(item.keys.map(&:to_s))
        else
          keys << item.to_s
        end
      end.uniq
  end

  def resolved_form_fields
    explicit_fields = Array(resolved_crud_config.dig(:form, :fields))
    fields =
      if explicit_fields.present?
        explicit_fields.filter_map { |item| normalize_form_field(item) }
      else
        inferred_form_fields
      end

    fields.presence || inferred_form_fields
  end

  def resolved_excluded_field_keys
    Array(resolved_crud_config[:excluded_fields]).map(&:to_s).reject(&:blank?)
  end

  def resolved_readonly_field_keys
    Array(resolved_crud_config[:readonly_fields]).map(&:to_s).reject(&:blank?)
  end

  def resolved_autocomplete_field_keys
    Array(resolved_crud_config[:autocomplete_fields]).map(&:to_s).reject(&:blank?)
  end

  def resolved_prepopulated_field_config
    (resolved_crud_config[:prepopulated_fields] || {}).to_h.each_with_object({}) do |(field, value), memo|
      config = value.is_a?(Hash) ? value.deep_symbolize_keys : { fields: value }
      fields = Array(config[:fields] || config[:from]).map(&:to_s).reject(&:blank?)
      next if fields.empty?

      memo[field.to_s] = {
        fields: fields,
        separator: config[:separator].presence
      }.compact
    end
  end

  def resolved_form_layout
    raw_layout = resolved_crud_config.dig(:form, :layout)
    normalized_layout = normalize_form_layout(raw_layout)
    assigned_fields = normalized_layout.fetch(:sections).flat_map { |section| section.fetch(:fields) }
    assigned_inlines = normalized_layout.fetch(:sections).flat_map { |section| section.fetch(:inlines) }

    missing_fields = resolved_form_fields.map { |field| field.fetch(:key) } - assigned_fields
    missing_inlines = resolved_inline_formsets.map { |inline| inline.fetch(:key) } - assigned_inlines

    if missing_fields.any? || missing_inlines.any?
      sections = normalized_layout.fetch(:sections)
      if sections.empty?
        sections << default_form_layout_section(fields: missing_fields, inlines: missing_inlines)
      else
        sections[-1] = sections[-1].merge(
          fields: (sections[-1].fetch(:fields) + missing_fields).uniq,
          inlines: (sections[-1].fetch(:inlines) + missing_inlines).uniq
        )
      end
    end

    normalized_layout
  end

  def normalize_form_layout(raw_layout)
    config =
      if raw_layout.is_a?(Hash)
        raw_layout.deep_symbolize_keys
      elsif raw_layout.present?
        { sections: raw_layout }
      else
        {}
      end

    sections = Array(config[:sections]).filter_map { |section| normalize_form_layout_section(section) }
    sections = [ default_form_layout_section ] if sections.empty?

    {
      type: %w[tabs sections].include?(config[:type].to_s) ? config[:type].to_s : "sections",
      sections: sections
    }
  end

  def normalize_form_layout_section(section)
    config = section.to_h.deep_symbolize_keys
    key = config[:key].to_s.presence || config[:title].to_s.parameterize.presence || SecureRandom.hex(4)
    fields = Array(config[:fields]).map(&:to_s).select { |field| resolved_form_fields.any? { |item| item.fetch(:key) == field } }
    inlines = Array(config[:inlines]).map(&:to_s).select { |inline| resolved_inline_formsets.any? { |item| item.fetch(:key) == inline } }
    return if fields.empty? && inlines.empty?

    {
      key: key,
      title: config[:title].presence,
      description: config[:description].presence,
      columns: normalized_form_layout_columns(config[:columns]),
      fields: fields,
      inlines: inlines
    }.compact
  end

  def default_form_layout_section(fields: nil, inlines: nil)
    {
      key: "default",
      columns: 2,
      fields: fields || resolved_form_fields.map { |field| field.fetch(:key) },
      inlines: inlines || resolved_inline_formsets.map { |inline| inline.fetch(:key) }
    }
  end

  def normalized_form_layout_columns(value)
    columns = value.to_i
    columns = 2 if columns <= 0
    columns.clamp(1, 4)
  end

  def resolved_inline_formsets
    @resolved_inline_formsets ||=
      Array(resolved_crud_config.dig(:form, :inlines)).filter_map do |item|
        normalize_inline_formset(item)
      end
  end

  def normalize_inline_formset(item)
    config = item.to_h.deep_symbolize_keys
    association = (config[:association].presence || config[:key]).to_s
    return if association.blank?

    reflection = crud_model.reflect_on_association(association.to_sym)
    inline_model = resolve_inline_model(config[:model], reflection)
    return unless inline_model

    fields = Array(config[:fields]).filter_map { |field| normalize_inline_form_field(field, inline_model) }
    return if fields.empty?

    key = (config[:param_key].presence || "#{association}_attributes").to_s
    permit_fields = ([ :id, :_destroy ] + fields.map { |field| field.fetch(:key).to_sym }).uniq

    {
      key: key,
      association: association,
      label: config[:label].presence || association.humanize,
      addLabel: config[:add_label].presence || "添加#{config[:item_label].presence || association.singularize.humanize}",
      allowDestroy: config.key?(:allow_destroy) ? ActiveModel::Type::Boolean.new.cast(config[:allow_destroy]) : true,
      syncMissing: config.key?(:sync_missing) ? ActiveModel::Type::Boolean.new.cast(config[:sync_missing]) : true,
      fields: fields,
      permitFields: permit_fields
    }
  end

  def resolve_inline_model(model_config, reflection)
    if model_config.present?
      return model_config if model_config.is_a?(Class)
      return model_config.to_s.safe_constantize
    end

    reflection&.klass
  end

  def normalize_inline_form_field(item, inline_model)
    config = item.to_h.deep_symbolize_keys
    key = config[:key].to_s
    return if key.blank?

    column = inline_model.columns_hash[key]
    relation_config = normalize_relation_config(config[:relation], key, inline_model)
    return unless column || relation_config.present? || ActiveModel::Type::Boolean.new.cast(config[:virtual])

    field_type = (config[:type].presence || infer_form_type(column, key)).to_s
    multiple = if config.key?(:multiple)
      ActiveModel::Type::Boolean.new.cast(config[:multiple])
    else
      field_type == "inline" || key.end_with?("_ids")
    end

    {
      key: key,
      label: config[:label].presence || key.humanize,
      type: field_type == "inline" ? "select" : field_type,
      required: config.key?(:required) ? ActiveModel::Type::Boolean.new.cast(config[:required]) : default_required_for_column(column),
      placeholder: config[:placeholder],
      options: normalize_field_options(config[:options], relation_config),
      multiple: multiple,
      relation: normalized_relation_payload(relation_config, key),
      helpText: config[:help_text].presence,
      span: normalized_form_field_span(config[:span])
    }.compact
  end

  def inferred_form_fields
    editable_columns = crud_model.columns.reject do |column|
      DEFAULT_IGNORED_COLUMNS.include?(column.name) ||
        column.name == crud_model.primary_key ||
        resolved_excluded_field_keys.include?(column.name)
    end

    editable_columns.map do |column|
      {
        key: column.name,
        label: column.name.humanize,
        type: infer_form_type(column).to_s,
        required: !column.null && column.default.nil?,
        span: column.type == :text ? 2 : 1
      }.merge(default_form_field_alias_options(column.name))
    end
  end

  def normalize_form_field(item)
    raw_config = item.to_h.deep_symbolize_keys
    key = raw_config[:key].to_s
    return if resolved_excluded_field_keys.include?(key)

    config = default_form_field_alias_options(key).deep_merge(raw_config)
    key = config[:key].to_s
    return unless form_field_allowed?(key, config)

    column = crud_model.columns_hash[key]
    field_type = (config[:type].presence || infer_form_type(column, key)).to_s
    relation_config = normalize_relation_config(config[:relation], key)
    multiple = if config.key?(:multiple)
      ActiveModel::Type::Boolean.new.cast(config[:multiple])
    else
      field_type == "inline" || key.end_with?("_ids")
    end

    {
      key: key,
      label: config[:label].presence || key.humanize,
      type: field_type,
      required: config.key?(:required) ? ActiveModel::Type::Boolean.new.cast(config[:required]) : default_required_for_column(column),
      placeholder: config[:placeholder],
      options: normalize_field_options(config[:options], relation_config),
      multiple: multiple,
      disabledOnEdit: ActiveModel::Type::Boolean.new.cast(config[:disabled_on_edit]),
      readOnly: ActiveModel::Type::Boolean.new.cast(config[:read_only]),
      readOnlyOnCreate: ActiveModel::Type::Boolean.new.cast(config[:read_only_on_create]),
      helpText: config[:help_text].presence,
      prepopulateFrom: normalize_prepopulate_from(config[:prepopulate_from]),
      prepopulateSeparator: config[:prepopulate_separator].presence,
      permissionMatrix: (permission_matrix_config(config[:matrix]) if field_type == "permission_matrix"),
      relation: normalized_relation_payload(relation_config, key),
      span: normalized_form_field_span(config[:span] || default_form_field_span(field_type))
    }.compact
  end

  def default_form_field_span(field_type)
    field_type.to_s == "textarea" ? 2 : 1
  end

  def normalized_form_field_span(value)
    span = value.to_i
    return nil if span <= 0

    span.clamp(1, 4)
  end

  def normalize_prepopulate_from(raw_value)
    values = Array(raw_value).map(&:to_s).reject(&:blank?)
    values.presence
  end

  def default_form_field_alias_options(key)
    key = key.to_s
    options = {}

    options[:read_only] = true if resolved_readonly_field_keys.include?(key)

    if (prepopulate_config = resolved_prepopulated_field_config[key])
      options[:prepopulate_from] = prepopulate_config.fetch(:fields)
      options[:prepopulate_separator] = prepopulate_config[:separator] if prepopulate_config[:separator].present?
    end

    if resolved_autocomplete_field_keys.include?(key)
      options[:type] = :inline if key.end_with?("_ids")
      options[:multiple] = true if key.end_with?("_ids")
      options[:relation] = default_autocomplete_relation_config(key)
    end

    options
  end

  def default_autocomplete_relation_config(key)
    model = resolve_relation_model(nil, key)
    search_fields =
      if model
        %w[name title key email username].select { |field| model.column_names.include?(field) }
      else
        []
      end

    {
      remote_search: true,
      search_fields: search_fields.presence,
      limit: 20
    }.compact
  end

  def form_field_allowed?(key, config)
    return false if key.blank?
    return false if resolved_excluded_field_keys.include?(key)
    return true if crud_model.column_names.include?(key)
    return true if relation_field?(key, config)
    return false unless ActiveModel::Type::Boolean.new.cast(config[:virtual])

    crud_model.method_defined?(key) && crud_model.method_defined?("#{key}=")
  end

  def relation_field?(key, config)
    config[:relation].present? || (key.end_with?("_ids") && crud_model.method_defined?(key) && crud_model.method_defined?("#{key}="))
  end

  def permission_matrix_config(matrix_config = nil)
    return nil unless defined?(Permission) && Permission.table_exists?

    config = matrix_config.present? ? matrix_config.to_h.deep_symbolize_keys : {}
    preferred_actions = Array(config[:actions]).map(&:to_s).presence || %w[read create update destroy]
    permissions = Permission.order(:resource, :action, :key).to_a
    actions = (preferred_actions + permissions.map(&:action)).uniq

    resources = permissions.group_by(&:resource).map do |resource, items|
      {
        key: resource,
        label: resource.to_s.humanize,
        permissions: items.index_by(&:action).transform_values do |permission|
          {
            id: permission.id,
            key: permission.key,
            name: permission.name
          }
        end
      }
    end

    { actions: actions, resources: resources }
  rescue StandardError
    nil
  end

  def default_required_for_column(column)
    return false unless column

    !column.null && column.default.nil?
  end

  def normalize_relation_config(raw_relation, key, owner_model = crud_model)
    config = raw_relation.present? ? raw_relation.to_h.deep_symbolize_keys : {}
    model = resolve_relation_model(config[:model], key, owner_model)
    return nil unless model

    {
      model: model,
      label_method: (config[:label_method] || config[:label] || :name).to_sym,
      value_method: (config[:value_method] || :id).to_sym,
      order: config[:order],
      limit: config[:limit].to_i.positive? ? config[:limit].to_i : 500,
      remote_search: ActiveModel::Type::Boolean.new.cast(config[:remote_search]),
      search_fields: normalize_relation_search_fields(model, config[:search_fields], config[:label_method] || config[:label] || :name)
    }
  rescue StandardError
    nil
  end

  def normalize_relation_search_fields(model, raw_fields, fallback_field)
    fields = Array(raw_fields).map(&:to_s)
    fields = [ fallback_field.to_s ] if fields.empty?
    fields.select { |field| model.column_names.include?(field) }
  end

  def normalized_relation_payload(relation_config, key)
    return nil unless relation_config

    {
      remoteSearch: relation_config.fetch(:remote_search),
      path: relation_config.fetch(:remote_search) ? relation_options_path_for_field(key) : nil
    }.compact
  end

  def relation_options_path_for_field(key)
    "#{crud_index_path}/relation-options/#{key}"
  end

  def resolve_relation_model(model_config, key, owner_model = crud_model)
    if model_config.present?
      return model_config if model_config.is_a?(Class)
      return model_config.to_s.safe_constantize
    end

    if key.end_with?("_id")
      reflection = owner_model.reflect_on_association(key.delete_suffix("_id").to_sym)
      return reflection.klass if reflection
      return key.delete_suffix("_id").classify.safe_constantize
    end

    return unless key.end_with?("_ids")

    key.delete_suffix("_ids").singularize.classify.safe_constantize
  end

  def normalize_field_options(raw_options, relation_config = nil)
    options = raw_options.respond_to?(:call) ? instance_exec(&raw_options) : raw_options
    options = relation_option_records(relation_config) if options.blank? && relation_config.present?

    Array(options).map do |item|
      if item.is_a?(Hash)
        value = item.key?(:value) ? item[:value] : item["value"]
        label = item.key?(:label) ? item[:label] : item["label"]
        {
          label: label.presence || value,
          value: value
        }
      else
        { label: item.to_s, value: item }
      end
    end
  end

  def relation_option_records(relation_config, query = nil)
    model = relation_config.fetch(:model)
    label_method = relation_config.fetch(:label_method)
    value_method = relation_config.fetch(:value_method)
    limit = relation_config.fetch(:limit)

    scope = model.all
    scope = scope.where(deleted_at: nil) if model.column_names.include?("deleted_at")
    scope = apply_relation_search(scope, relation_config, query)
    scope = if relation_config[:order].present?
      scope.order(relation_config[:order])
    elsif model.column_names.include?(label_method.to_s)
      scope.order(label_method)
    else
      scope.order(value_method)
    end

    scope.limit(limit).map do |record|
      {
        label: record.public_send(label_method).to_s,
        value: record.public_send(value_method)
      }
    end
  rescue StandardError
    []
  end

  def apply_relation_search(scope, relation_config, query)
    query = query.to_s.strip
    return scope if query.blank?

    model = relation_config.fetch(:model)
    search_fields = relation_config.fetch(:search_fields)
    return scope if search_fields.empty?

    pattern = "%#{ActiveRecord::Base.sanitize_sql_like(query.downcase)}%"
    table_name = model.connection.quote_table_name(model.table_name)
    where_sql = search_fields.map do |field|
      column = model.connection.quote_column_name(field)
      "LOWER(CAST(#{table_name}.#{column} AS TEXT)) LIKE :search"
    end.join(" OR ")

    scope.where(where_sql, search: pattern)
  end

  def relation_config_for_field(field_key)
    key = field_key.to_s
    return nil if key.blank?

    Array(resolved_crud_config.dig(:form, :fields)).each do |raw_field|
      config = raw_field.to_h.deep_symbolize_keys
      next unless config[:key].to_s == key

      relation_config = normalize_relation_config(config[:relation], key)
      return relation_config if relation_config
    end

    Array(resolved_crud_config.dig(:form, :inlines)).each do |raw_inline|
      inline_config = raw_inline.to_h.deep_symbolize_keys
      association = (inline_config[:association].presence || inline_config[:key]).to_s
      reflection = crud_model.reflect_on_association(association.to_sym)
      inline_model = resolve_inline_model(inline_config[:model], reflection)
      next unless inline_model

      Array(inline_config[:fields]).each do |raw_field|
        config = raw_field.to_h.deep_symbolize_keys
        next unless config[:key].to_s == key

        relation_config = normalize_relation_config(config[:relation], key, inline_model)
        return relation_config if relation_config
      end
    end

    nil
  end

  def infer_form_type(column, key = nil)
    return :inline if column.nil? && key.to_s.end_with?("_ids")

    case column.type
    when :boolean
      :boolean
    when :text
      :textarea
    when :integer, :float, :decimal
      :number
    when :datetime, :date, :time
      :datetime
    else
      :text
    end
  end

  def infer_display_type(column)
    return :text unless column

    case column.type
    when :boolean
      :boolean
    when :datetime, :date, :time
      :datetime
    when :integer, :float, :decimal
      :number
    else
      :text
    end
  end

  def serialized_record(record)
    serializable_keys = (resolved_table_columns.map { |column| column.fetch(:key) } + resolved_form_fields.map { |field| field.fetch(:key) }).uniq

    payload = serializable_keys.each_with_object({ id: record.id }) do |key, data|
      data[key] = serialize_value(record.public_send(key)) if record.respond_to?(key)
    end
    resolved_inline_formsets.each do |inline|
      payload[inline.fetch(:key)] = serialized_inline_formset(record, inline)
    end
    payload
  end

  def serialized_inline_formset(record, inline)
    association = inline.fetch(:association)
    return [] unless record.respond_to?(association)

    record.public_send(association).map do |child|
      inline.fetch(:fields).each_with_object({ id: child.id }) do |field, payload|
        key = field.fetch(:key)
        payload[key] = serialize_value(child.public_send(key)) if child.respond_to?(key)
      end
    end
  end

  def serialize_value(value)
    return value.map { |item| serialize_value(item) } if value.is_a?(Array)
    return value.to_hash.transform_values { |item| serialize_value(item) } if value.respond_to?(:to_hash)
    return value.iso8601 if value.respond_to?(:iso8601)

    value
  end

  def normalized_filters_param
    raw_filters = params[:filters]
    return {} if raw_filters.blank?

    raw_filters.respond_to?(:to_unsafe_h) ? raw_filters.to_unsafe_h : raw_filters.to_h
  end

  def resolved_audit_payload
    config = resolved_audit_config
    return { enabled: false, records: [] } unless config.fetch(:enabled)

    {
      enabled: true,
      records: resolved_audit_logs
    }
  end

  def resolved_audit_config
    config = resolved_crud_config.fetch(:audit, {})
    enabled = config.key?(:enabled) ? ActiveModel::Type::Boolean.new.cast(config[:enabled]) : true

    limit = config[:limit].to_i
    limit = DEFAULT_AUDIT_LIMIT if limit <= 0
    limit = [ limit, 200 ].min

    {
      enabled: enabled,
      limit: limit
    }
  end

  def resolved_audit_logs
    return [] unless audit_log_available?

    AdminAuditLog.includes(:actor)
      .where(auditable_type: crud_model.name)
      .order(created_at: :desc)
      .limit(resolved_audit_config.fetch(:limit))
      .map { |item| serialize_audit_log(item) }
  end

  def audit_log_available?
    defined?(AdminAuditLog) && AdminAuditLog.table_exists?
  rescue StandardError
    false
  end

  def restore_from_audit_log!(audit_log)
    snapshot = restore_snapshot_for(audit_log)

    if audit_log.action == "create" && snapshot.blank?
      record = crud_model.find(audit_log.auditable_id)
      authorize record, :destroy?
      snapshot_before = audited_snapshot(record)
      record.destroy!
      log_audit!(
        action: "rollback",
        auditable: record,
        audited_changes: snapshot_before,
        metadata: { sourceAuditLogId: audit_log.id, rollbackAction: "destroy_created", snapshotBefore: snapshot_before }
      )
      return record
    end

    raise ArgumentError, "这条审计记录缺少可回滚快照。" if snapshot.blank?

    record = find_or_initialize_restored_record(audit_log, snapshot)
    authorize record, record.new_record? ? :create? : :update?
    snapshot_before = record.persisted? ? audited_snapshot(record) : {}

    apply_snapshot_to_record!(record, snapshot)

    snapshot_after = audited_snapshot(record)
    log_audit!(
      action: "rollback",
      auditable: record,
      audited_changes: diff_snapshots(snapshot_before, snapshot_after),
      metadata: { sourceAuditLogId: audit_log.id, snapshotBefore: snapshot_before, snapshotAfter: snapshot_after }
    )

    record
  end

  def restore_snapshot_for(audit_log)
    metadata = audit_log.metadata || {}
    snapshot = metadata["snapshotBefore"] || metadata[:snapshotBefore]
    return snapshot if snapshot.present?

    if audit_log.action == "destroy"
      return audit_log.audited_changes || {}
    end

    if audit_log.action == "update"
      legacy_update_snapshot(audit_log)
    end
  end

  def legacy_update_snapshot(audit_log)
    changes = audit_log.audited_changes || {}
    snapshot = { crud_model.primary_key => audit_log.auditable_id }
    changes.each do |key, value|
      next unless value.is_a?(Array) && value.size >= 2

      snapshot[key] = value.first
    end
    snapshot
  end

  def find_or_initialize_restored_record(audit_log, snapshot)
    primary_key = crud_model.primary_key
    id = snapshot[primary_key] || snapshot[primary_key.to_sym] || audit_log.auditable_id
    record = crud_model.find_by(primary_key => id)
    return record if record

    crud_model.new(primary_key => id)
  end

  def apply_snapshot_to_record!(record, snapshot)
    attrs = snapshot.stringify_keys.slice(*restorable_snapshot_keys)
    attrs.delete(crud_model.primary_key) if record.persisted?
    attrs = normalize_inline_formset_params(attrs, record: record)
    record.assign_attributes(attrs)
    record.save!
  end

  def restorable_snapshot_keys
    (crud_model.column_names + resolved_inline_formsets.map { |inline| inline.fetch(:key).to_s } + resolved_form_fields.map { |field| field.fetch(:key).to_s }).uniq
  end

  def audited_snapshot(record)
    snapshot = audited_snapshot_keys.each_with_object({}) do |key, payload|
      if record.respond_to?(key)
        payload[key] = serialize_value(record.public_send(key))
      elsif record.has_attribute?(key)
        payload[key] = serialize_value(record.public_send(key))
      end
    end
    resolved_inline_formsets.each do |inline|
      snapshot[inline.fetch(:key)] = serialized_inline_formset(record, inline)
    end
    snapshot
  end

  def audited_snapshot_keys
    (resolved_permit_fields.map do |item|
      if item.is_a?(Hash)
        item.keys
      else
        item
      end
    end.flatten.map(&:to_s) + [ crud_model.primary_key, (soft_delete_column if soft_delete_enabled?) ].compact).uniq
  end

  def diff_snapshots(before, after)
    before = (before || {}).stringify_keys
    after = (after || {}).stringify_keys

    (before.keys + after.keys).uniq.each_with_object({}) do |key, changes|
      previous_value = before[key]
      current_value = after[key]
      next if serialize_value(previous_value).to_json == serialize_value(current_value).to_json

      changes[key] = [ previous_value, current_value ]
    end
  end

  def log_audit!(action:, auditable:, audited_changes:, metadata: {})
    return unless audit_log_available?

    AdminAuditLogger.record!(
      action: action,
      actor: current_user,
      auditable: auditable,
      audited_changes: serialize_value(audited_changes || {}),
      metadata: {
        path: request.path,
        method: request.request_method,
        requestId: request.request_id,
        ip: request.remote_ip,
        userAgent: request.user_agent
      }.merge(metadata || {})
    )
  rescue StandardError
    nil
  end

  def serialize_audit_log(item)
    {
      id: item.id,
      action: item.action,
      auditableId: item.auditable_id,
      auditableType: item.auditable_type,
      actor: item.actor&.slice(:id, :name, :username, :email),
      auditedChanges: item.audited_changes || {},
      metadata: item.metadata || {},
      restorable: restorable_audit_log?(item),
      restorePath: "#{crud_index_path}/audit-logs/#{item.id}/restore",
      createdAt: item.created_at.iso8601
    }
  end

  def restorable_audit_log?(item)
    return false unless policy(crud_model).update?
    return false if item.action == "rollback"

    metadata = item.metadata || {}
    metadata["snapshotBefore"].present? || item.action.in?(%w[create destroy update])
  end
end
