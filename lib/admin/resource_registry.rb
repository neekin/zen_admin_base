module Admin
  class ResourceRegistry
    Entry = Struct.new(
      :route_key,
      :model,
      :path,
      :label,
      :icon,
      :priority,
      :navigation,
      :crud,
      keyword_init: true
    )

    class << self
      def register(model_or_name, path: nil, label: nil, icon: "AppstoreOutlined", priority: 100, navigation: true, crud: {})
        model = resolve_model(model_or_name)
        raise ArgumentError, "无法解析后台模型：#{model_or_name.inspect}" unless model

        route_key = model.model_name.route_key
        entry = Entry.new(
          route_key: route_key,
          model: model,
          path: path.presence || route_key.dasherize,
          label: label.presence || model.model_name.human(count: 2),
          icon: icon.to_s.presence || "AppstoreOutlined",
          priority: priority.to_i,
          navigation: ActiveModel::Type::Boolean.new.cast(navigation),
          crud: crud.to_h.deep_symbolize_keys
        )

        entries[route_key] = entry
      end

      def fetch(route_key)
        entries[route_key.to_s]
      end

      def all
        entries.values.sort_by(&:priority)
      end

      def navigation_items
        all.select(&:navigation)
      end

      def clear!
        @entries = {}
      end

      def load_default!(registration_file: Rails.root.join("app/admin/resources.rb"))
        clear!
        load(registration_file) if File.exist?(registration_file)
        self
      end

      private

      def entries
        @entries ||= {}
      end

      def resolve_model(model_or_name)
        return model_or_name if model_or_name.is_a?(Class)

        model_or_name.to_s.safe_constantize
      end
    end
  end
end
