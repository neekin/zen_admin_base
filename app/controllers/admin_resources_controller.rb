class AdminResourcesController < ApplicationController
  include AdminCrudResource

  before_action :resolve_admin_resource_entry!

  private

  def resolve_admin_resource_entry!
    @admin_resource_entry = Admin::ResourceRegistry.fetch(params[:admin_resource_key])
    raise ActionController::RoutingError, "Not Found" unless @admin_resource_entry
  end

  def crud_model
    @admin_resource_entry.model
  end

  def resolved_crud_config
    model_config =
      if crud_model.respond_to?(:admin_crud_config)
        crud_model.admin_crud_config
      else
        {}
      end

    model_config.deep_merge(@admin_resource_entry.crud || {})
  end

  def crud_index_path
    "/admin/#{@admin_resource_entry.path}"
  end
end
