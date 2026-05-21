class GuidesController < ApplicationController
  skip_before_action :authenticate_user!, only: :index
  skip_before_action :share_inertia_props, only: :index

  layout "public"

  def index
  end
end
