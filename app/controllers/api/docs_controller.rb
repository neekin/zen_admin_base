class Api::DocsController < ApplicationController
  skip_before_action :share_inertia_props

  DOCS_JWT_EXPIRES_IN = 12.hours

  layout false
  before_action :ensure_api_docs_available!

  def openapi
    spec = Api::OpenapiSpecBuilder.new(base_url: request.base_url).build
    render json: spec
  end

  def swagger
    @openapi_url = api_docs_openapi_url
    @docs_token_expires_at = DOCS_JWT_EXPIRES_IN.from_now
    @docs_token = JsonWebToken.encode(
      {
        sub: current_user.id,
        typ: "access",
        roles: current_user.roles.order(:key).pluck(:key),
        purpose: "api_docs"
      },
      expires_in: DOCS_JWT_EXPIRES_IN
    )
    render :swagger
  end

  private

  def ensure_api_docs_available!
    production_mode = Rails.env.production? || ActiveModel::Type::Boolean.new.cast(Rails.application.config.x.api_docs_force_production)
    return unless production_mode
    return if ActiveModel::Type::Boolean.new.cast(ENV["ENABLE_API_DOCS"])

    raise ActionController::RoutingError, "Not Found"
  end
end
