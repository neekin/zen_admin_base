require "csv"

module AdminCrudResource
  extend ActiveSupport::Concern

  DEFAULT_IGNORED_COLUMNS = %w[id created_at updated_at password_digest].freeze
  DEFAULT_COMPONENT = "Crud/Resource".freeze
  DEFAULT_PER_PAGE = 20
  DEFAULT_MAX_PER_PAGE = 100
  DEFAULT_PER_PAGE_OPTIONS = [ 10, 20, 50, 100 ].freeze
  DEFAULT_AUDIT_LIMIT = 50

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

    scope = apply_crud_search(crud_model.all)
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
        audit: resolved_audit_payload,
        search: resolved_search_config,
        filters: resolved_filter_fields,
        sorts: resolved_sort_fields,
        table: resolved_table_payload,
        form: { fields: resolved_form_fields },
        records: paginated_scope.map { |record| serialized_record(record) }
      }
    }
  end

  def create
    authorize crud_model

    record = crud_model.new(filtered_crud_params(:create))

    if record.save
      log_audit!(action: "create", auditable: record, audited_changes: record.saved_changes)
      redirect_success(resolved_messages.fetch(:create))
    else
      redirect_failure(record.errors.full_messages.to_sentence)
    end
  end

  def update
    record = crud_model.find(params[:id])
    authorize record

    if record.update(filtered_crud_params(:update))
      log_audit!(action: "update", auditable: record, audited_changes: record.saved_changes)
      redirect_success(resolved_messages.fetch(:update))
    else
      redirect_failure(record.errors.full_messages.to_sentence)
    end
  end

  def destroy
    record = crud_model.find(params[:id])
    authorize record
    snapshot = audited_snapshot(record)

    if record.destroy
      log_audit!(action: "destroy", auditable: record, audited_changes: snapshot)
      redirect_success(resolved_messages.fetch(:destroy))
    else
      redirect_failure(record.errors.full_messages.to_sentence)
    end
  end

  def bulk
    authorize crud_model, :index?

    action_config = resolved_bulk_actions.find { |item| item.fetch(:key) == params[:action_key].to_s }
    return redirect_failure("不支持的批量操作。") unless action_config

    records = bulk_target_records
    processed_count = 0

    ActiveRecord::Base.transaction do
      records.each do |record|
        apply_bulk_action!(record, action_config)
        processed_count += 1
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

    scope = apply_crud_search(crud_model.all)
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

  private

  def redirect_success(message)
    redirect_back fallback_location: url_for(action: :index), notice: message
  end

  def redirect_failure(message)
    redirect_back fallback_location: url_for(action: :index), alert: message
  end

  def bulk_target_records
    ids = Array(params[:ids]).map(&:to_s).reject(&:blank?).uniq
    raise ArgumentError, "请至少选择一条记录。" if ids.empty?

    records = crud_model.where(crud_model.primary_key => ids).to_a
    raise ArgumentError, "未找到可操作记录。" if records.empty?

    records
  end

  def apply_bulk_action!(record, action_config)
    case action_config.fetch(:kind)
    when "destroy"
      authorize record, :destroy?
      snapshot = audited_snapshot(record)
      record.destroy!
      log_audit!(
        action: "destroy",
        auditable: record,
        audited_changes: snapshot,
        metadata: { bulkAction: action_config.fetch(:key) }
      )
    when "update"
      authorize record, :update?
      record.update!(action_config.fetch(:changes))
      log_audit!(
        action: "update",
        auditable: record,
        audited_changes: record.saved_changes,
        metadata: { bulkAction: action_config.fetch(:key) }
      )
    else
      raise ArgumentError, "不支持的批量操作类型。"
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
      canDestroy: policy(crud_model).destroy?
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
        raw_actions = resolved_crud_config[:bulk_actions]
        return [] if raw_actions == false

        actions =
          if raw_actions.present?
            normalize_bulk_actions(raw_actions)
          else
            default_bulk_actions
          end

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

  def normalize_bulk_actions(raw_actions)
    Array(raw_actions).filter_map do |item|
      config = item.to_h.deep_symbolize_keys
      key = config[:key].to_s
      next if key.blank?

      kind = config[:kind].to_s
      kind = "update" if kind.blank?
      next unless %w[update destroy].include?(kind)

      changes =
        if kind == "update"
          (config[:changes] || {}).to_h.deep_symbolize_keys
        else
          {}
        end
      next if kind == "update" && changes.blank?

      {
        key: key,
        label: config[:label].presence || key.humanize,
        kind: kind,
        requiresConfirm: config.key?(:requires_confirm) ? ActiveModel::Type::Boolean.new.cast(config[:requires_confirm]) : (kind == "destroy"),
        successMessage: config[:success_message],
        changes: changes
      }
    end
  end

  def bulk_action_permitted?(action)
    case action.fetch(:kind)
    when "destroy"
      policy(crud_model).destroy?
    when "update"
      policy(crud_model).update?
    else
      false
    end
  end

  def resolved_param_key
    resolved_crud_config[:param_key].presence || crud_model.model_name.param_key
  end

  def resolved_permit_fields
    permit_fields = resolved_crud_config[:permit_fields]
    return normalize_explicit_permit_fields(permit_fields) if permit_fields.present?

    resolved_form_fields.map do |field|
      key = field.fetch(:key).to_s
      permit_as_array_field?(key, field) ? { key.to_sym => [] } : key.to_sym
    end
  end

  def normalize_explicit_permit_fields(permit_fields)
    Array(permit_fields).filter_map do |field|
      case field
      when Hash
        field.to_h.each_with_object([]) do |(key, value), items|
          key_symbol = key.to_sym
          if value.is_a?(Array) || value.to_s == "array" || permit_as_array_field?(key.to_s)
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

  def permit_as_array_field?(key, field = nil)
    resolved_field = field || resolved_form_fields.find { |item| item[:key].to_s == key.to_s }
    return false unless resolved_field

    resolved_field[:multiple] || resolved_field[:type].to_s == "inline" || key.to_s.end_with?("_ids")
  end

  def crud_params
    params.require(resolved_param_key).permit(*resolved_permit_fields)
  end

  def filtered_crud_params(context)
    attrs = crud_params.to_h
    readonly_keys = readonly_field_keys_for_context(context)
    attrs.except(*readonly_keys)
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
        {
          label: item[:label].presence || item["label"].presence || item[:value] || item["value"],
          value: item[:value] || item["value"]
        }
      else
        { label: item.to_s, value: item }
      end
    end
  end

  def infer_filter_options(key)
    return [ { label: "启用", value: true }, { label: "停用", value: false } ] if crud_model.columns_hash[key]&.type == :boolean

    crud_model.distinct.order(key).limit(100).pluck(key).compact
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
      perPage: pagination.fetch(:perPage)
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

    columns.presence || inferred_table_columns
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

  def inferred_form_fields
    editable_columns = crud_model.columns.reject do |column|
      DEFAULT_IGNORED_COLUMNS.include?(column.name) || column.name == crud_model.primary_key
    end

    editable_columns.map do |column|
      {
        key: column.name,
        label: column.name.humanize,
        type: infer_form_type(column).to_s,
        required: !column.null && column.default.nil?
      }
    end
  end

  def normalize_form_field(item)
    config = item.to_h.deep_symbolize_keys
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
      prepopulateSeparator: config[:prepopulate_separator].presence
    }.compact
  end

  def normalize_prepopulate_from(raw_value)
    values = Array(raw_value).map(&:to_s).reject(&:blank?)
    values.presence
  end

  def form_field_allowed?(key, config)
    return false if key.blank?
    return true if crud_model.column_names.include?(key)
    return true if relation_field?(key, config)
    return false unless ActiveModel::Type::Boolean.new.cast(config[:virtual])

    crud_model.method_defined?(key) && crud_model.method_defined?("#{key}=")
  end

  def relation_field?(key, config)
    config[:relation].present? || (key.end_with?("_ids") && crud_model.method_defined?(key) && crud_model.method_defined?("#{key}="))
  end

  def default_required_for_column(column)
    return false unless column

    !column.null && column.default.nil?
  end

  def normalize_relation_config(raw_relation, key)
    config = raw_relation.present? ? raw_relation.to_h.deep_symbolize_keys : {}
    model = resolve_relation_model(config[:model], key)
    return nil unless model

    {
      model: model,
      label_method: (config[:label_method] || config[:label] || :name).to_sym,
      value_method: (config[:value_method] || :id).to_sym,
      order: config[:order],
      limit: config[:limit].to_i.positive? ? config[:limit].to_i : 500
    }
  rescue StandardError
    nil
  end

  def resolve_relation_model(model_config, key)
    if model_config.present?
      return model_config if model_config.is_a?(Class)
      return model_config.to_s.safe_constantize
    end

    return unless key.end_with?("_ids")

    key.delete_suffix("_ids").singularize.classify.safe_constantize
  end

  def normalize_field_options(raw_options, relation_config = nil)
    options = raw_options.respond_to?(:call) ? instance_exec(&raw_options) : raw_options
    options = relation_options(relation_config) if options.blank? && relation_config.present?

    Array(options).map do |item|
      if item.is_a?(Hash)
        {
          label: item[:label].presence || item["label"].presence || item[:value] || item["value"],
          value: item[:value] || item["value"]
        }
      else
        { label: item.to_s, value: item }
      end
    end
  end

  def relation_options(relation_config)
    model = relation_config.fetch(:model)
    label_method = relation_config.fetch(:label_method)
    value_method = relation_config.fetch(:value_method)
    limit = relation_config.fetch(:limit)

    scope = model.all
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

    serializable_keys.each_with_object({ id: record.id }) do |key, payload|
      payload[key] = serialize_value(record.public_send(key)) if record.respond_to?(key)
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

  def audited_snapshot(record)
    audited_snapshot_keys.each_with_object({}) do |key, payload|
      if record.respond_to?(key)
        payload[key] = serialize_value(record.public_send(key))
      elsif record.has_attribute?(key)
        payload[key] = serialize_value(record.public_send(key))
      end
    end
  end

  def audited_snapshot_keys
    (resolved_permit_fields.map do |item|
      if item.is_a?(Hash)
        item.keys
      else
        item
      end
    end.flatten.map(&:to_s) + [ crud_model.primary_key ]).uniq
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
      createdAt: item.created_at.iso8601
    }
  end
end
