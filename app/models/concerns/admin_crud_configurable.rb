module AdminCrudConfigurable
  extend ActiveSupport::Concern

  included do
    class_attribute :admin_crud_settings, instance_accessor: false, default: {}
  end

  class_methods do
    def configure_admin_crud(config = {})
      normalized = config.to_h.deep_symbolize_keys
      self.admin_crud_settings = admin_crud_settings.deep_dup.deep_merge(normalized)
    end

    def admin_crud_config
      admin_crud_settings.deep_dup.deep_symbolize_keys
    end
  end
end
