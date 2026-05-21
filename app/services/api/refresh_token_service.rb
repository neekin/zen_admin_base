require "digest"
require "securerandom"

module Api
  class RefreshTokenService
    class InvalidTokenError < StandardError; end
    class ExpiredTokenError < StandardError; end

    DEFAULT_EXPIRES_IN = 30.days
    TOKEN_BYTES = 48

    class << self
      def issue!(user:, ip:, user_agent:, expires_in: DEFAULT_EXPIRES_IN, family_id: nil)
        token = SecureRandom.urlsafe_base64(TOKEN_BYTES)
        digest = digest_token(token)
        expires_at = Time.current + expires_in

        record = user.api_refresh_tokens.create!(
          token_digest: digest,
          family_id: family_id.presence || SecureRandom.uuid,
          expires_at: expires_at,
          last_used_at: Time.current,
          last_used_ip: ip,
          last_used_user_agent: user_agent.to_s.truncate(500)
        )

        {
          token: token,
          expires_at: record.expires_at,
          record: record
        }
      end

      def rotate!(raw_token:, ip:, user_agent:, expires_in: DEFAULT_EXPIRES_IN)
        token_record = find_by_raw_token(raw_token)
        raise InvalidTokenError, "invalid_refresh_token" unless token_record
        handle_revoked_token!(token_record) if token_record.revoked_at.present?

        ApiRefreshToken.transaction do
          token_record.lock!
          validate_rotatable!(token_record)
          refreshed = issue!(
            user: token_record.user,
            ip: ip,
            user_agent: user_agent,
            expires_in: expires_in,
            family_id: token_record.family_id
          )

          token_record.update!(
            revoked_at: Time.current,
            revoke_reason: "rotated",
            rotated_to_token_digest: refreshed.fetch(:record).token_digest,
            last_used_at: Time.current,
            last_used_ip: ip,
            last_used_user_agent: user_agent.to_s.truncate(500)
          )
          refreshed
        end
      end

      def revoke!(raw_token:, reason: "logout")
        token_record = find_by_raw_token(raw_token)
        return false unless token_record
        return true if token_record.revoked_at.present?

        token_record.revoke!(reason: reason)
        true
      end

      private

      def validate_rotatable!(token_record)
        if token_record.revoked_at.present?
          handle_revoked_token!(token_record, mark_reuse: false)
        end

        if token_record.expires_at <= Time.current
          token_record.revoke!(reason: "expired") unless token_record.revoked_at.present?
          raise ExpiredTokenError, "refresh_token_expired"
        end

        token_record
      end

      def handle_revoked_token!(token_record, mark_reuse: true)
        if token_record.revoke_reason == "rotated"
          mark_family_reuse!(token_record) if mark_reuse
          raise InvalidTokenError, "refresh_token_reused"
        end

        raise InvalidTokenError, "refresh_token_revoked"
      end

      def mark_family_reuse!(token_record)
        now = Time.current
        ApiRefreshToken.family(token_record.family_id).update_all(
          revoked_at: now,
          revoke_reason: "reuse_detected",
          reuse_detected_at: now,
          updated_at: now
        )
      end

      def find_by_raw_token(raw_token)
        token = raw_token.to_s.strip
        return nil if token.blank?

        digest = digest_token(token)
        token_record = ApiRefreshToken.find_by(token_digest: digest)
        return nil unless token_record
        return nil unless secure_compare(token_record.token_digest, digest)

        token_record
      end

      def digest_token(token)
        Digest::SHA256.hexdigest(token.to_s)
      end

      def secure_compare(left, right)
        return false unless left.bytesize == right.bytesize

        ActiveSupport::SecurityUtils.secure_compare(left, right)
      end
    end
  end
end
