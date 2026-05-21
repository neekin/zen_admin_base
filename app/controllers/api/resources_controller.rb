class Api::ResourcesController < Api::BaseController
  skip_before_action :authenticate_api_request!
  before_action :resolve_api_resource_entry!
  before_action :authenticate_api_resource!

  DEFAULT_PER_PAGE = 20
  DEFAULT_MAX_PER_PAGE = 100

  def index
    authorize_api_resource!(api_model, :index?)

    records = apply_api_scope
    records = apply_api_search(records)
    records = apply_api_filters(records)
    records = apply_api_sort(records)

    total_count = records.count
    paginated_records, pagination = apply_api_pagination(records, total_count)

    render json: {
      data: paginated_records.map { |record| serialize_api_record(record) },
      meta: {
        pagination: pagination,
        query: {
          q: params[:q].to_s,
          filters: normalized_filters_param,
          sortBy: pagination.fetch(:sortBy),
          sortDirection: pagination.fetch(:sortDirection)
        }
      }
    }
  end

  def show
    record = api_model.find(params[:id])
    authorize_api_resource!(record, :show?)

    render json: { data: serialize_api_record(record) }
  end

  def create
    permitted_attrs = api_resource_params
    record = api_model.new(permitted_attrs)
    authorize_api_resource!(record, :create?)

    if record.save
      snapshot_after = audited_snapshot(record)
      log_api_audit!(
        action: "api.create",
        auditable: record,
        audited_changes: snapshot_after,
        metadata: { requestPayload: permitted_attrs, snapshotAfter: snapshot_after }
      )
      render json: { data: serialize_api_record(record) }, status: :created
    else
      render_api_error(
        :validation_failed,
        status: :unprocessable_entity,
        details: { messages: record.errors.full_messages }
      )
    end
  end

  def update
    record = api_model.find(params[:id])
    authorize_api_resource!(record, :update?)
    permitted_attrs = api_resource_params
    snapshot_before = audited_snapshot(record)

    if record.update(permitted_attrs)
      snapshot_after = audited_snapshot(record)
      log_api_audit!(
        action: "api.update",
        auditable: record,
        audited_changes: diff_snapshots(snapshot_before, snapshot_after),
        metadata: { requestPayload: permitted_attrs, snapshotBefore: snapshot_before, snapshotAfter: snapshot_after }
      )
      render json: { data: serialize_api_record(record) }
    else
      render_api_error(
        :validation_failed,
        status: :unprocessable_entity,
        details: { messages: record.errors.full_messages }
      )
    end
  end

  def destroy
    record = api_model.find(params[:id])
    authorize_api_resource!(record, :destroy?)
    snapshot_before = audited_snapshot(record)
    record.destroy!
    log_api_audit!(
      action: "api.destroy",
      auditable: record,
      audited_changes: snapshot_before,
      metadata: { snapshotBefore: snapshot_before }
    )

    head :no_content
  end

  private

  attr_reader :api_resource_entry

  def resolve_api_resource_entry!
    @api_resource_entry = Api::ResourceRegistry.fetch(params[:api_version], params[:api_resource_key])
    raise ActionController::RoutingError, "Not Found" unless api_resource_entry
  end

  def authenticate_api_resource!
    return if api_resource_entry.auth == false || api_resource_entry.auth.to_s == "none"

    authenticate_api_request!
  end

  def api_model
    api_resource_entry.model
  end

  def apply_api_scope
    configured_scope = api_resource_entry.scope
    scope =
      if configured_scope.respond_to?(:call)
        instance_exec(&configured_scope)
      elsif configured_scope.present?
        configured_scope
      else
        api_model.all
      end

    scope = scope.where(deleted_at: nil) if api_model.column_names.include?("deleted_at")
    api_resource_entry.order.present? ? scope.order(api_resource_entry.order) : scope
  end

  def apply_api_search(scope)
    query = params[:q].to_s.strip
    search_fields = api_resource_entry.search_fields
    return scope if query.blank? || search_fields.blank?

    table_name = api_model.connection.quote_table_name(api_model.table_name)
    pattern = "%#{ActiveRecord::Base.sanitize_sql_like(query.downcase)}%"
    where_sql = search_fields.map do |field|
      quoted_column = api_model.connection.quote_column_name(field)
      "LOWER(CAST(#{table_name}.#{quoted_column} AS TEXT)) LIKE :search"
    end.join(" OR ")

    scope.where(where_sql, search: pattern)
  end

  def apply_api_filters(scope)
    filters = normalized_filters_param
    return scope if filters.blank?

    api_resource_entry.filter_fields.each do |field_config|
      raw_value = filters[field_config.fetch(:key)]
      next if raw_value.blank?

      scope = apply_single_filter(scope, field_config, raw_value)
    end

    scope
  end

  def apply_single_filter(scope, field_config, raw_value)
    key = field_config.fetch(:key)
    column_type = api_model.columns_hash[key]&.type

    if field_config.fetch(:type) == "date_range"
      return apply_date_range_filter(scope, key, raw_value, column_type)
    end

    if field_config.fetch(:multiple)
      values = raw_value.is_a?(Array) ? raw_value : raw_value.to_s.split(",")
      normalized_values = values.map { |value| cast_filter_value(value, column_type) }.compact
      return scope if normalized_values.empty?

      return scope.where(key => normalized_values)
    end

    if field_config.fetch(:type) == "text"
      table_name = api_model.connection.quote_table_name(api_model.table_name)
      quoted_column = api_model.connection.quote_column_name(key)
      pattern = "%#{ActiveRecord::Base.sanitize_sql_like(raw_value.to_s.strip)}%"
      return scope.where("#{table_name}.#{quoted_column} LIKE ?", pattern)
    end

    scope.where(key => cast_filter_value(raw_value, column_type))
  end

  def apply_date_range_filter(scope, key, raw_value, column_type)
    values = Array(raw_value)
    from_value = parse_filter_time(values[0], :begin, column_type)
    to_value = parse_filter_time(values[1], :end, column_type)
    return scope if from_value.nil? && to_value.nil?

    table_name = api_model.connection.quote_table_name(api_model.table_name)
    quoted_column = api_model.connection.quote_column_name(key)

    if from_value && to_value
      scope.where("#{table_name}.#{quoted_column} BETWEEN ? AND ?", from_value, to_value)
    elsif from_value
      scope.where("#{table_name}.#{quoted_column} >= ?", from_value)
    else
      scope.where("#{table_name}.#{quoted_column} <= ?", to_value)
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

  def apply_api_sort(scope)
    sort_state = resolved_sort_state

    table_name = api_model.connection.quote_table_name(api_model.table_name)
    quoted_column = api_model.connection.quote_column_name(sort_state.fetch(:key))
    scope.reorder(Arel.sql("#{table_name}.#{quoted_column} #{sort_state.fetch(:direction)}"))
  end

  def apply_api_pagination(scope, total_count)
    config = resolved_pagination_config
    requested_page = params[:page].to_i
    requested_page = 1 if requested_page <= 0

    requested_per_page = params[:per_page].to_i
    requested_per_page = config.fetch(:default_per_page) if requested_per_page <= 0
    per_page = [ requested_per_page, config.fetch(:max_per_page) ].min

    total_pages = (total_count.to_f / per_page).ceil
    total_pages = 1 if total_pages <= 0

    page = [ requested_page, total_pages ].min
    offset = (page - 1) * per_page

    paginated_scope = scope.offset(offset).limit(per_page)
    sort_state = resolved_sort_state
    pagination = {
      page: page,
      perPage: per_page,
      total: total_count,
      totalPages: total_pages,
      hasPrev: page > 1,
      hasNext: page < total_pages,
      sortBy: sort_state.fetch(:key),
      sortDirection: sort_state.fetch(:direction)
    }

    [ paginated_scope, pagination ]
  end

  def resolved_pagination_config
    config = api_resource_entry.pagination.to_h.deep_symbolize_keys

    default_per_page = config[:default_per_page].to_i
    default_per_page = DEFAULT_PER_PAGE if default_per_page <= 0

    max_per_page = config[:max_per_page].to_i
    max_per_page = DEFAULT_MAX_PER_PAGE if max_per_page <= 0

    default_per_page = [ default_per_page, max_per_page ].min
    {
      default_per_page: default_per_page,
      max_per_page: max_per_page
    }
  end

  def normalized_filters_param
    raw_filters = params[:filters]
    return {} if raw_filters.blank?

    filters = raw_filters.respond_to?(:to_unsafe_h) ? raw_filters.to_unsafe_h : raw_filters.to_h
    filters.to_h.stringify_keys
  end

  def resolved_sort_state
    allowed_sort_keys = api_resource_entry.sort_fields
    default_sort = api_resource_entry.default_sort

    sort_by = params[:sort_by].to_s
    sort_by = default_sort.fetch(:key) unless allowed_sort_keys.include?(sort_by)

    direction = params[:sort_direction].to_s.downcase
    direction = default_sort.fetch(:direction) unless %w[asc desc].include?(direction)

    { key: sort_by, direction: direction }
  end

  def api_resource_params
    return @api_resource_params if defined?(@api_resource_params)
    return {} if api_resource_entry.permit.blank?

    permitted = params.require(api_model.model_name.param_key).permit(*api_resource_entry.permit).to_h
    @api_resource_params = permitted.reject do |key, _value|
      !api_field_permitted?(key, :write)
    end
  end

  def authorize_api_resource!(record, query)
    return unless api_resource_entry.policy
    return if api_service_token?
    return if current_api_user.nil? && api_resource_entry.auth == false

    authorize record, query
  end

  def serialize_api_record(record)
    serializer = api_resource_entry.serializer

    case serializer
    when Proc
      instance_exec(record, &serializer)
    else
      serialize_with_config(record, serializer.to_h.deep_symbolize_keys)
    end
  end

  def serialize_with_config(record, config)
    only = Array(config[:only]).map(&:to_s)
    except = Array(config[:except]).map(&:to_s)
    methods = Array(config[:methods]).map(&:to_s)

    attrs =
      if only.present?
        only.index_with { |key| record.public_send(key) if record.respond_to?(key) }
      else
        record.attributes.except("password_digest", *except)
      end

    methods.each do |method_name|
      attrs[method_name] = record.public_send(method_name) if record.respond_to?(method_name)
    end

    attrs = attrs.select { |key, _value| api_field_permitted?(key, :read) }
    attrs.transform_values { |value| serialize_value(value) }
  end

  def api_field_permitted?(field, action)
    permissions = api_resource_entry.field_permissions[field.to_s] || {}
    required_permission = permissions[action.to_sym]
    return true if required_permission.blank?
    return true if api_service_token?
    return true if current_api_user&.super_admin?

    current_api_user&.permission_keys&.include?(required_permission)
  end

  def log_api_audit!(action:, auditable:, audited_changes:, metadata: {})
    return unless api_audit_enabled?

    AdminAuditLogger.record!(
      action: action,
      actor: current_api_user,
      auditable: auditable,
      audited_changes: serialize_value(audited_changes || {}),
      metadata: {
        source: "api",
        apiVersion: api_resource_entry.version,
        apiResource: api_resource_entry.route_key,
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

  def api_audit_enabled?
    api_resource_entry.audit && defined?(AdminAuditLog) && AdminAuditLog.table_exists?
  rescue StandardError
    false
  end

  def audited_snapshot(record)
    record.attributes.except("password_digest").transform_values { |value| serialize_value(value) }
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

  def serialize_value(value)
    return value.iso8601 if value.respond_to?(:iso8601)
    return value.map { |item| serialize_value(item) } if value.is_a?(Array)
    return value.to_hash.transform_values { |item| serialize_value(item) } if value.respond_to?(:to_hash)

    value
  end
end
