class Api::ErrorsController < Api::BaseController
  skip_before_action :authenticate_api_request!

  def not_found
    render_api_error(:not_found, status: :not_found)
  end
end
