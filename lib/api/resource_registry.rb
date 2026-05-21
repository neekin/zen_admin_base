module Api
  class ResourceRegistry
    Entry = Struct.new(
      :route_key,
      :model,
      :version,
      :path,
      :name,
      :description,
      :only,
      :auth,
      :policy,
      :permit,
      :serializer,
      :scope,
      :order,
      :search_fields,
      :filter_fields,
      :sort_fields,
      :default_sort,
      :pagination,
      :field_permissions,
      :audit,
      keyword_init: true
    )

    DEFAULT_ACTIONS = %i[index show create update destroy].freeze
    DEFAULT_PAGINATION = { default_per_page: 20, max_per_page: 100 }.freeze

    class << self
      def register(model_or_name, version: :v1, path: nil, only: DEFAULT_ACTIONS, auth: :jwt, policy: true,
        permit: [], serializer: {}, scope: nil, order: nil, name: nil, description: nil, search_fields: [],
        filter_fields: [], sort_fields: [], default_sort: nil, pagination: {}, field_permissions: {}, audit: true)
        model = resolve_model(model_or_name)
        raise ArgumentError, "无法解析 API 模型：#{model_or_name.inspect}" unless model

        route_key = model.model_name.route_key
        configured_sort_fields = normalize_sort_fields(model, sort_fields)
        resolved_default_sort = normalize_default_sort(model, default_sort, configured_sort_fields, order)
        entry = Entry.new(
          route_key: route_key,
          model: model,
          version: version.to_s,
          path: path.presence || route_key.dasherize,
          name: name.presence || model.model_name.human,
          description: description.presence || "#{model.model_name.human} API 资源",
          only: normalize_actions(only),
          auth: auth,
          policy: ActiveModel::Type::Boolean.new.cast(policy),
          permit: Array(permit).map(&:to_sym),
          serializer: serializer || {},
          scope: scope,
          order: order,
          search_fields: normalize_search_fields(model, search_fields),
          filter_fields: normalize_filter_fields(model, filter_fields),
          sort_fields: configured_sort_fields,
          default_sort: resolved_default_sort,
          pagination: normalize_pagination(pagination),
          field_permissions: normalize_field_permissions(model, field_permissions),
          audit: ActiveModel::Type::Boolean.new.cast(audit)
        )

        entries[entry_key(version, route_key)] = entry
      end

      def fetch(version, route_key)
        entries[entry_key(version, route_key)]
      end

      def all
        entries.values.sort_by { |entry| [ entry.version, entry.path ] }
      end

      def for_version(version)
        all.select { |entry| entry.version == version.to_s }
      end

      def clear!
        @entries = {}
      end

      def load_default!(registration_file: Rails.root.join("app/api/resources.rb"))
        clear!
        load(registration_file) if File.exist?(registration_file)
        self
      end

      private

      def entries
        @entries ||= {}
      end

      def entry_key(version, route_key)
        "#{version}:#{route_key}"
      end

      def resolve_model(model_or_name)
        return model_or_name if model_or_name.is_a?(Class)

        model_or_name.to_s.safe_constantize
      end

      def normalize_actions(actions)
        Array(actions).map(&:to_sym).select { |action| DEFAULT_ACTIONS.include?(action) }.presence || DEFAULT_ACTIONS
      end

      def normalize_search_fields(model, fields)
        Array(fields).map(&:to_s).select { |field| model.column_names.include?(field) }
      end

      def normalize_filter_fields(model, fields)
        Array(fields).filter_map do |item|
          config = item.is_a?(Hash) ? item.deep_symbolize_keys : { key: item }
          key = config[:key].to_s
          next if key.blank?
          next unless model.column_names.include?(key)

          type = (config[:type].presence || infer_filter_type(model.columns_hash[key])).to_s
          {
            key: key,
            type: type,
            multiple: ActiveModel::Type::Boolean.new.cast(config[:multiple])
          }
        end
      end

      def infer_filter_type(column)
        return :boolean if column&.type == :boolean
        return :date_range if %i[datetime date time].include?(column&.type)

        :select
      end

      def normalize_sort_fields(model, fields)
        normalized = Array(fields).map(&:to_s).select { |field| model.column_names.include?(field) }
        return normalized if normalized.present?

        %w[id created_at updated_at].select { |field| model.column_names.include?(field) }.presence || [ model.primary_key ]
      end

      def normalize_default_sort(model, default_sort, sort_fields, order)
        if default_sort.is_a?(Hash)
          config = default_sort.deep_symbolize_keys
          key = config[:key].to_s
          direction = normalize_sort_direction(config[:direction])
          return { key: key, direction: direction } if sort_fields.include?(key)
        end

        if order.is_a?(Hash)
          key, direction = order.to_h.first
          key = key.to_s
          direction = normalize_sort_direction(direction)
          return { key: key, direction: direction } if sort_fields.include?(key)
        end

        { key: sort_fields.first.to_s, direction: "asc" }
      end

      def normalize_sort_direction(value)
        direction = value.to_s.downcase
        %w[asc desc].include?(direction) ? direction : "asc"
      end

      def normalize_pagination(pagination)
        config = DEFAULT_PAGINATION.merge((pagination || {}).to_h.deep_symbolize_keys)
        default_per_page = config[:default_per_page].to_i
        default_per_page = DEFAULT_PAGINATION[:default_per_page] if default_per_page <= 0

        max_per_page = config[:max_per_page].to_i
        max_per_page = DEFAULT_PAGINATION[:max_per_page] if max_per_page <= 0
        max_per_page = [ max_per_page, 500 ].min
        default_per_page = [ default_per_page, max_per_page ].min

        {
          default_per_page: default_per_page,
          max_per_page: max_per_page
        }
      end

      def normalize_field_permissions(model, field_permissions)
        (field_permissions || {}).to_h.each_with_object({}) do |(field, permission_config), permissions|
          key = field.to_s
          next if key.blank?
          next unless model.column_names.include?(key) || model.method_defined?(key)

          config =
            case permission_config
            when Hash
              permission_config.deep_symbolize_keys
            else
              { read: permission_config, write: permission_config }
            end

          normalized = {
            read: config[:read].to_s.presence,
            write: config[:write].to_s.presence
          }.compact
          permissions[key] = normalized if normalized.present?
        end
      end
    end
  end
end
