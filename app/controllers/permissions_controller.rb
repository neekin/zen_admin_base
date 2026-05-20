class PermissionsController < ApplicationController
  include AdminCrudResource

  admin_crud_for Permission
end
