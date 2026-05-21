class ApplicationController < ActionController::Base
  include Pundit::Authorization

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  before_action :authenticate_user!
  before_action :share_inertia_props

  rescue_from Pundit::NotAuthorizedError, with: :user_not_authorized

  helper_method :current_user

  private

  def current_user
    @current_user ||= User.includes(roles: :permissions).find_by(id: session[:user_id]) if session[:user_id]
  end

  def authenticate_user!
    return if current_user&.active_for_authentication?

    store_return_to_location
    reset_session
    session[:return_to] = @return_to_location if @return_to_location.present?

    if request.headers["X-Inertia"].present?
      response.set_header("X-Inertia-Location", login_path)
      head :conflict
    else
      redirect_to login_path
    end
  end

  def store_return_to_location
    return unless request.get?
    return if request.path == login_path
    return unless request.format.html? || request.headers["X-Inertia"].present?

    @return_to_location = request.fullpath
  end

  def share_inertia_props
    inertia_share do
      {
        auth: {
          currentUser: current_user_payload,
          permissions: current_user&.permission_keys || []
        },
        admin: {
          registeredResources: registered_admin_resources_payload
        },
        notifications: notification_payload,
        flash: {
          notice: flash.notice,
          alert: flash.alert
        }
      }
    end
  end

  def current_user_payload
    return unless current_user

    {
      id: current_user.id,
      name: current_user.name,
      username: current_user.username,
      email: current_user.email,
      active: current_user.active?,
      roles: current_user.roles.order(:name).pluck(:name),
      roleKeys: current_user.roles.order(:key).pluck(:key)
    }
  end

  def notification_payload
    return { unreadCount: 0, recent: [] } unless current_user

    recent_notifications = current_user.user_notifications.recent.limit(8)

    {
      unreadCount: current_user.user_notifications.unread.count,
      recent: recent_notifications.map(&:payload)
    }
  end

  def registered_admin_resources_payload
    Admin::ResourceRegistry.navigation_items.map do |entry|
      {
        key: entry.route_key,
        label: entry.label,
        href: "/admin/#{entry.path}",
        permission: "#{entry.route_key}.read",
        icon: entry.icon
      }
    end
  end

  def user_not_authorized
    render inertia: "Errors/Status",
           props: {
             status: 403,
             title: "没有权限访问",
             subtitle: "当前账号缺少执行此操作所需的权限。"
           },
           status: :forbidden
  end
end
