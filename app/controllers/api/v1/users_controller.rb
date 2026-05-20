class Api::V1::UsersController < Api::BaseController
  def index
    render json: {
      users: User.active.order(:name).map do |user|
        {
          id: user.id,
          name: user.name,
          email: user.email
        }
      end
    }
  end
end
