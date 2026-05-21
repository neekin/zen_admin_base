class SessionsController < ApplicationController
  skip_before_action :authenticate_user!, only: %i[new create]

  def new
    return redirect_to admin_root_path if current_user

    render inertia: "Auth/Login"
  end

  def create
    login_value = login_params[:login].presence || login_params[:email]
    user = User.find_for_login(login_value)

    if user&.authenticate(login_params[:password]) && user.active_for_authentication?
      return_to = safe_return_to_path(session.delete(:return_to))
      target_path = return_to || admin_root_path
      reset_session
      session[:user_id] = user.id
      user.update!(last_sign_in_at: Time.current)

      if request.headers["X-Inertia"].present?
        flash[:notice] = "登录成功"
        inertia_location(target_path)
      else
        redirect_to(target_path, notice: "登录成功")
      end
    else
      redirect_to login_path, alert: "账号或密码不正确，或账号已停用。"
    end
  end

  def destroy
    reset_session
    redirect_to login_path, notice: "已退出登录"
  end

  private

  def login_params
    params.require(:session).permit(:login, :email, :password)
  end

  def safe_return_to_path(path)
    return if path.blank?

    uri = URI.parse(path)
    return if uri.host.present? || uri.scheme.present?

    normalized = path.start_with?("/") ? path : "/#{path}"
    return if normalized.start_with?("//")

    normalized
  rescue URI::InvalidURIError
    nil
  end
end
