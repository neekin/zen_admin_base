module AdminCrudConfigurable
  extend ActiveSupport::Concern

  included do
    class_attribute :admin_crud_settings, instance_accessor: false, default: {}
  end

  class_methods do
    def configure_admin_crud(config = {})
      normalized = normalize_admin_crud_settings(config.to_h.deep_symbolize_keys)
      self.admin_crud_settings = admin_crud_settings.deep_dup.deep_merge(normalized)
    end

    def configure_django_admin(config = {})
      configure_admin_crud(config)
    end

    def admin_crud_config
      admin_crud_settings.deep_dup.deep_symbolize_keys
    end

    private

    ADMIN_ALIAS_KEYS = %i[
      actions
      autocomplete_fields
      exclude
      fieldsets
      fields
      list_display
      list_editable
      list_filter
      list_per_page
      max_per_page
      ordering
      per_page_options
      prepopulated_fields
      readonly_fields
      search_fields
      search_placeholder
    ].freeze

    def normalize_admin_crud_settings(config)
      alias_config = {}
      alias_config = alias_config.deep_merge(normalize_search_aliases(config))
      alias_config = alias_config.deep_merge(normalize_filter_aliases(config))
      alias_config = alias_config.deep_merge(normalize_sort_aliases(config))
      alias_config = alias_config.deep_merge(normalize_table_aliases(config))
      alias_config = alias_config.deep_merge(normalize_pagination_aliases(config))
      alias_config = alias_config.deep_merge(normalize_form_aliases(config))
      alias_config = alias_config.deep_merge(normalize_action_aliases(config))

      alias_config.deep_merge(config.except(*ADMIN_ALIAS_KEYS))
    end

    def normalize_search_aliases(config)
      search = {}
      search[:fields] = Array(config[:search_fields]).map(&:to_sym) if config.key?(:search_fields)
      search[:placeholder] = config[:search_placeholder] if config[:search_placeholder].present?
      search.present? ? { search: search } : {}
    end

    def normalize_filter_aliases(config)
      return {} unless config.key?(:list_filter)

      {
        filter_fields: Array(config[:list_filter]).filter_map do |item|
          if item.is_a?(Hash)
            item.deep_symbolize_keys
          else
            key = item.to_s.delete_prefix(":")
            key.blank? ? nil : { key: key.to_sym }
          end
        end
      }
    end

    def normalize_sort_aliases(config)
      return {} unless config.key?(:ordering)

      order_items = Array(config[:ordering]).map(&:to_s).reject(&:blank?)
      sort_fields = order_items.map { |item| item.delete_prefix("-").to_sym }.uniq
      first_order = order_items.first.to_s
      default_key = first_order.delete_prefix("-")
      default_direction = first_order.start_with?("-") ? :desc : :asc

      {
        sort_fields: sort_fields,
        default_sort: { key: default_key.to_sym, direction: default_direction }
      }
    end

    def normalize_table_aliases(config)
      table = {}

      if config.key?(:list_display)
        table[:columns] = Array(config[:list_display]).filter_map do |item|
          normalize_list_display_item(item)
        end
      end

      table[:list_editable] = Array(config[:list_editable]).map(&:to_sym) if config.key?(:list_editable)
      table.present? ? { table: table } : {}
    end

    def normalize_list_display_item(item)
      if item.is_a?(Hash)
        return item.deep_symbolize_keys
      end

      key = item.to_s.delete_prefix(":")
      return if key.blank?

      column = { key: key.to_sym }
      column[:virtual] = true unless column_names.include?(key)
      column
    end

    def normalize_pagination_aliases(config)
      pagination = {}
      pagination[:default_per_page] = config[:list_per_page] if config[:list_per_page].present?
      pagination[:per_page_options] = config[:per_page_options] if config[:per_page_options].present?
      pagination[:max_per_page] = config[:max_per_page] if config[:max_per_page].present?
      pagination.present? ? { pagination: pagination } : {}
    end

    def normalize_form_aliases(config)
      form = {}
      standard = {}

      readonly_fields = Array(config[:readonly_fields]).map(&:to_sym)
      excluded_fields = Array(config[:exclude]).map(&:to_sym)
      prepopulated_fields = normalize_prepopulated_field_aliases(config[:prepopulated_fields])
      autocomplete_fields = Array(config[:autocomplete_fields]).map(&:to_sym)

      standard[:readonly_fields] = readonly_fields if readonly_fields.present?
      standard[:excluded_fields] = excluded_fields if excluded_fields.present?
      standard[:prepopulated_fields] = prepopulated_fields if prepopulated_fields.present?
      standard[:autocomplete_fields] = autocomplete_fields if autocomplete_fields.present?

      fieldsets = normalize_fieldsets(config[:fieldsets])
      field_names = normalize_field_names(config[:fields])
      field_names = fieldsets.flat_map { |section| section.fetch(:fields) } if field_names.empty? && fieldsets.present?

      if field_names.present?
        form[:fields] = field_names.map { |field| admin_field_config(field, standard) }
      end

      if fieldsets.present?
        form[:layout] = {
          type: :sections,
          sections: fieldsets
        }
      end

      form.present? ? standard.merge(form: form) : standard
    end

    def normalize_fieldsets(raw_fieldsets)
      Array(raw_fieldsets).filter_map.with_index do |item, index|
        title = nil
        config =
          if item.is_a?(Hash)
            item.deep_symbolize_keys
          elsif item.is_a?(Array) && item.size == 2
            title = item[0]
            item[1].to_h.deep_symbolize_keys
          else
            {}
          end

        fields = normalize_field_names(config[:fields])
        next if fields.empty?

        {
          key: (config[:key].presence || title.to_s.parameterize.presence || "fieldset_#{index + 1}"),
          title: config[:title].presence || title,
          description: config[:description].presence,
          columns: config[:columns].presence || 2,
          fields: fields
        }.compact
      end
    end

    def normalize_field_names(raw_fields)
      Array(raw_fields).flat_map { |item| item.is_a?(Array) ? item : [ item ] }.map(&:to_sym).uniq
    end

    def normalize_prepopulated_field_aliases(raw_config)
      (raw_config || {}).to_h.each_with_object({}) do |(field, value), memo|
        key = field.to_sym
        memo[key] =
          if value.is_a?(Hash)
            value.deep_symbolize_keys
          else
            { fields: Array(value).map(&:to_sym) }
          end
      end
    end

    def admin_field_config(field, standard)
      key = field.to_sym
      config = { key: key }

      config[:read_only] = true if Array(standard[:readonly_fields]).include?(key)

      if (prepopulate = standard.dig(:prepopulated_fields, key))
        config[:prepopulate_from] = Array(prepopulate[:fields] || prepopulate[:from]).map(&:to_sym)
        config[:prepopulate_separator] = prepopulate[:separator] if prepopulate[:separator].present?
      end

      if Array(standard[:autocomplete_fields]).include?(key)
        config[:type] = :inline if key.to_s.end_with?("_ids")
        config[:multiple] = true if key.to_s.end_with?("_ids")
        config[:relation] = { remote_search: true, limit: 20 }
      end

      config
    end

    def normalize_action_aliases(config)
      return {} unless config.key?(:actions)

      {
        admin_actions: Array(config[:actions]).filter_map do |action|
          if action.is_a?(Hash)
            action.deep_symbolize_keys
          else
            key = action.to_s.delete_prefix(":")
            next if key.blank?

            {
              key: key.to_sym,
              label: key.humanize,
              kind: :custom,
              handler: key.to_sym,
              permission: :update
            }
          end
        end
      }
    end
  end
end
