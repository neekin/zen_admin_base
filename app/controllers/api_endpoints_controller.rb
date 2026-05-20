class ApiEndpointsController < ApplicationController
  include AdminCrudResource

  admin_crud_for ApiEndpoint
end
