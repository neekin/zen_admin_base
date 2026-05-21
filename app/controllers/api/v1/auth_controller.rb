class Api::V1::AuthController < Api::BaseController
  skip_before_action :authenticate_api_request!, only: %i[create refresh destroy]

  ACCESS_TOKEN_EXPIRES_IN = 24.hours
  REFRESH_TOKEN_EXPIRES_IN = 30.days

  def create
    user = User.find_for_login(login_param)

    if user&.authenticate(params[:password].to_s) && user.active_for_authentication?
      refresh = issue_refresh_token(user)
      render json: token_payload(user, refresh: refresh)
    else
      render_api_error(:invalid_login, status: :unauthorized)
    end
  end

  def show
    return render_api_error(:unauthorized, status: :unauthorized) unless current_api_user

    render json: { user: user_payload(current_api_user) }
  end

  def refresh
    refreshed = Api::RefreshTokenService.rotate!(
      raw_token: refresh_token_param,
      ip: request.remote_ip,
      user_agent: request.user_agent,
      expires_in: REFRESH_TOKEN_EXPIRES_IN
    )

    user = refreshed.fetch(:record).user
    render json: token_payload(user, refresh: refreshed)
  rescue Api::RefreshTokenService::InvalidTokenError => e
    render_api_error(e.message, status: :unauthorized)
  rescue Api::RefreshTokenService::ExpiredTokenError => e
    render_api_error(e.message, status: :unauthorized)
  end

  def destroy
    Api::RefreshTokenService.revoke!(raw_token: refresh_token_param, reason: "logout")
    head :no_content
  end

  private

  def login_param
    params[:login].presence || params.dig(:session, :login).presence || params[:email].presence
  end

  def refresh_token_param
    params[:refresh_token].presence || params[:refreshToken].presence || params.dig(:session, :refresh_token).presence
  end

  def issue_refresh_token(user)
    Api::RefreshTokenService.issue!(
      user: user,
      ip: request.remote_ip,
      user_agent: request.user_agent,
      expires_in: REFRESH_TOKEN_EXPIRES_IN
    )
  end

  def token_payload(user, refresh:)
    expires_at = ACCESS_TOKEN_EXPIRES_IN.from_now
    token = JsonWebToken.encode(
      {
        sub: user.id,
        typ: "access",
        roles: user.roles.order(:key).pluck(:key)
      },
      expires_in: ACCESS_TOKEN_EXPIRES_IN
    )

    {
      token: token,
      tokenType: "Bearer",
      expiresAt: expires_at.iso8601,
      refreshToken: refresh.fetch(:token),
      refreshExpiresAt: refresh.fetch(:expires_at).iso8601,
      user: user_payload(user)
    }
  end

  def user_payload(user)
    {
      id: user.id,
      name: user.name,
      username: user.username,
      email: user.email,
      roles: user.roles.order(:name).pluck(:name),
      roleKeys: user.roles.order(:key).pluck(:key),
      permissions: user.permission_keys
    }
  end
end
