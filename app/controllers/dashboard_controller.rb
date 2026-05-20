class DashboardController < ApplicationController
  def index
    authorize :dashboard

    render inertia: "Dashboard/Index", props: {
      metrics: {
        users: User.count,
        activeUsers: User.active.count,
        roles: Role.count,
        permissions: Permission.count,
        apiEndpoints: ApiEndpoint.count,
        enabledApiEndpoints: ApiEndpoint.enabled.count
      },
      recentUsers: User.includes(:roles).order(created_at: :desc).limit(5).map { |user| user_payload(user) },
      apiEndpoints: ApiEndpoint.order(:path).limit(8).map { |endpoint| api_endpoint_payload(endpoint) }
    }
  end

  private

  def user_payload(user)
    {
      id: user.id,
      name: user.name,
      email: user.email,
      active: user.active?,
      roles: user.roles.order(:name).pluck(:name),
      lastSignInAt: user.last_sign_in_at&.iso8601,
      createdAt: user.created_at.iso8601
    }
  end

  def api_endpoint_payload(endpoint)
    {
      id: endpoint.id,
      name: endpoint.name,
      path: endpoint.path,
      httpMethod: endpoint.http_method,
      enabled: endpoint.enabled?,
      description: endpoint.description
    }
  end
end
