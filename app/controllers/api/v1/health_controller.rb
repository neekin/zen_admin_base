class Api::V1::HealthController < Api::BaseController
  def show
    render json: {
      status: "ok",
      app: "Zen Admin Base",
      checked_at: Time.current.iso8601
    }
  end
end
