class AdminAuditLogger
  class << self
    def record!(action:, actor:, auditable:, audited_changes:, metadata: {})
      AdminAuditLog.create!(
        action: action,
        actor: actor,
        auditable: auditable,
        audited_changes: audited_changes || {},
        metadata: metadata || {},
        request_id: metadata&.dig(:requestId) || metadata&.dig("requestId"),
        ip: metadata&.dig(:ip) || metadata&.dig("ip"),
        user_agent: metadata&.dig(:userAgent) || metadata&.dig("userAgent")
      )
    end
  end
end
