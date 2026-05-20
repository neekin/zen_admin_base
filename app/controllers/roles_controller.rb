class RolesController < ApplicationController
  include AdminCrudResource

  admin_crud_for Role
end
