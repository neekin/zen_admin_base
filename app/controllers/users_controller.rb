class UsersController < ApplicationController
  def index
    authorize User

    render inertia: "Users/Index", props: {
      users: User.includes(:roles).order(:name).map { |user| user_payload(user) },
      roles: Role.order(:name).map { |role| role_payload(role) }
    }
  end

  def create
    authorize User

    user = User.new(user_params.except(:role_ids))
    sync_roles(user) if user.save
    publish_user_change_notification(user, "create") unless user.errors.any?

    redirect_after_write(user, users_path, "用户已创建")
  end

  def update
    user = User.find(params[:id])
    authorize user

    attrs = user_params.to_h
    role_ids = attrs.delete("role_ids")
    attrs.delete("password") if attrs["password"].blank?
    attrs.delete("password_confirmation") if attrs["password_confirmation"].blank?

    user.assign_attributes(attrs)
    sync_roles(user, role_ids) if user.save
    publish_user_change_notification(user, "update") unless user.errors.any?

    redirect_after_write(user, users_path, "用户已更新")
  end

  def destroy
    user = User.find(params[:id])
    authorize user

    deleted_user_name = user.name

    if user.destroy
      UserNotifications::Publisher.deliver!(
        user: current_user,
        kind: "warning",
        title: "用户已删除",
        body: "已删除账号：#{deleted_user_name}",
        metadata: { resource: "users", action: "destroy", name: deleted_user_name }
      )
      redirect_to users_path, notice: "用户已删除"
    else
      redirect_to users_path, alert: user.errors.full_messages.to_sentence
    end
  end

  private

  def user_params
    params.require(:user).permit(:name, :username, :email, :password, :password_confirmation, :active, role_ids: [])
  end

  def sync_roles(user, role_ids = user_params[:role_ids])
    user.role_ids = Array(role_ids).reject(&:blank?)
  end

  def user_payload(user)
    {
      id: user.id,
      name: user.name,
      username: user.username,
      email: user.email,
      active: user.active?,
      roleIds: user.role_ids,
      roles: user.roles.order(:name).pluck(:name),
      lastSignInAt: user.last_sign_in_at&.iso8601,
      createdAt: user.created_at.iso8601
    }
  end

  def role_payload(role)
    {
      id: role.id,
      name: role.name,
      key: role.key
    }
  end

  def redirect_after_write(record, path, success_message)
    if record.errors.any?
      redirect_to path, alert: record.errors.full_messages.to_sentence
    else
      redirect_to path, notice: success_message
    end
  end

  def publish_user_change_notification(user, action)
    action_copy = action == "create" ? "创建" : "更新"
    UserNotifications::Publisher.deliver!(
      user: current_user,
      kind: "success",
      title: "用户已#{action_copy}",
      body: "#{user.name}（#{user.username}）",
      metadata: { resource: "users", action: action, userId: user.id }
    )
  end
end
