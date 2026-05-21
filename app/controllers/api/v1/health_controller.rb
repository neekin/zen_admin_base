class Api::V1::HealthController < Api::BaseController
  skip_before_action :authenticate_api_request!

  def show
    render json: {
      status: "ok",
      app: "Zen Admin Base",
      checked_at: Time.current.iso8601
    }
  end
end
