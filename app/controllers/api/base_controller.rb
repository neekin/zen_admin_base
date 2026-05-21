class Api::BaseController < ActionController::API
  include Pundit::Authorization
  include ActionController::HttpAuthentication::Token::ControllerMethods

  before_action :enforce_api_rate_limit!
  before_action :authenticate_api_request!

  rescue_from StandardError do |error|
    handle_internal_api_error(error)
  end

  rescue_from ActiveRecord::RecordNotFound do
    render_api_error(:not_found, status: :not_found)
  end

  rescue_from ActionController::RoutingError do
    render_api_error(:not_found, status: :not_found)
  end

  rescue_from Pundit::NotAuthorizedError do
    render_api_error(:forbidden, status: :forbidden)
  end

  rescue_from ActionController::ParameterMissing do |error|
    render_api_error(
      :bad_request,
      status: :bad_request,
      message: "缺少必要参数：#{error.param}",
      details: { param: error.param }
    )
  end

  rescue_from ActionController::BadRequest do |error|
    render_api_error(:bad_request, status: :bad_request, message: error.message)
  end

  rescue_from ActiveRecord::RecordInvalid do |error|
    render_record_validation_error(error.record)
  end

  rescue_from ActiveRecord::RecordNotDestroyed do |error|
    render_api_error(
      :record_not_destroyed,
      status: :unprocessable_entity,
      details: validation_error_details(error.record)
    )
  end

  attr_reader :current_api_user

  protected

  def api_service_token?
    @api_service_token == true
  end

  def authenticate_api_request!
    return if authenticate_with_jwt
    return if authenticate_with_legacy_api_key

    render_api_error(:unauthorized, status: :unauthorized)
  end

  def pundit_user
    current_api_user
  end

  def bearer_token
    ActionController::HttpAuthentication::Token.token_and_options(request)&.first
  end

  def authenticate_with_jwt
    token = bearer_token
    return false if token.blank?

    payload = JsonWebToken.decode(token)
    @current_api_user = User.includes(roles: :permissions).find_by(id: payload["sub"])
    current_api_user&.active_for_authentication? || false
  rescue JsonWebToken::DecodeError
    false
  end

  def authenticate_with_legacy_api_key
    expected_token = ENV["ADMIN_API_KEY"]
    token = bearer_token
    return false if expected_token.blank? || token.blank?
    return false unless token.bytesize == expected_token.bytesize

    matched = ActiveSupport::SecurityUtils.secure_compare(token, expected_token)
    @api_service_token = true if matched
    matched
  end

  def render_api_error(code, status:, message: nil, details: nil)
    error_code = code.to_s
    payload = {
      error: error_code,
      code: error_code,
      message: message.presence || default_api_error_message(error_code),
      requestId: request.request_id,
      timestamp: Time.current.iso8601
    }
    payload[:details] = details if details.present?

    render json: payload, status: status
  end

  private

  def render_record_validation_error(record)
    render_api_error(
      :validation_failed,
      status: :unprocessable_entity,
      details: validation_error_details(record)
    )
  end

  def validation_error_details(record)
    {
      messages: record.errors.full_messages,
      errors: record.errors.to_hash(true)
    }
  end

  def handle_internal_api_error(error)
    raise error if performed?

    Rails.logger.error("[API_ERROR] #{error.class}: #{error.message}")
    Rails.logger.error(error.backtrace.join("\n")) if error.backtrace.present?

    details = Rails.env.production? ? nil : { exception: error.class.name }
    render_api_error(:internal_server_error, status: :internal_server_error, details: details)
  end

  def enforce_api_rate_limit!
    policy = resolved_rate_limit_policy
    key = "api-rate-limit:#{policy.fetch(:key)}:#{request.remote_ip}"
    limit = policy.fetch(:limit)
    period = policy.fetch(:period)
    now = Time.current
    reset_at = now + period

    count = Rails.cache.increment(key, 1, expires_in: period)
    if count.nil?
      Rails.cache.write(key, 1, expires_in: period)
      count = 1
    end

    remaining = [ limit - count.to_i, 0 ].max
    headers["X-RateLimit-Limit"] = limit.to_s
    headers["X-RateLimit-Remaining"] = remaining.to_s
    headers["X-RateLimit-Reset"] = reset_at.to_i.to_s
    return if count.to_i <= limit

    headers["Retry-After"] = period.to_i.to_s
    render_api_error(
      :too_many_requests,
      status: :too_many_requests,
      message: "请求过于频繁，请稍后再试",
      details: { retryAfter: period.to_i }
    )
  end

  def resolved_rate_limit_policy
    case request.path
    when "/api/v1/auth/login"
      { key: "auth-login", limit: 10, period: 60.seconds }
    when "/api/v1/auth/refresh"
      { key: "auth-refresh", limit: 20, period: 60.seconds }
    else
      { key: "api-default", limit: 300, period: 60.seconds }
    end
  end

  def default_api_error_message(code)
    case code.to_s
    when "unauthorized"
      "未授权访问"
    when "bad_request"
      "请求参数不正确"
    when "forbidden"
      "没有执行该操作的权限"
    when "not_found"
      "资源不存在"
    when "validation_failed"
      "请求参数校验失败"
    when "invalid_login"
      "用户名/邮箱或密码错误"
    when "invalid_refresh_token"
      "刷新令牌无效"
    when "refresh_token_expired"
      "刷新令牌已过期，请重新登录"
    when "refresh_token_revoked"
      "刷新令牌已失效，请重新登录"
    when "refresh_token_reused"
      "检测到刷新令牌复用，当前会话已全部失效"
    when "too_many_requests"
      "请求过于频繁，请稍后再试"
    when "record_not_destroyed"
      "资源删除失败"
    when "internal_server_error"
      "服务器处理失败"
    else
      "请求处理失败"
    end
  end
end
