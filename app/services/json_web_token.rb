require "base64"
require "openssl"

class JsonWebToken
  class DecodeError < StandardError; end
  class ExpiredSignature < DecodeError; end

  ALGORITHM = "HS256".freeze
  DEFAULT_EXPIRES_IN = 24.hours

  class << self
    def encode(payload = nil, expires_in: DEFAULT_EXPIRES_IN, **claims)
      now = Time.current.to_i
      body = payload.to_h.merge(claims).deep_stringify_keys.merge(
        "iat" => now,
        "exp" => now + expires_in.to_i
      )
      header = { typ: "JWT", alg: ALGORITHM }
      unsigned_token = [ encode_segment(header), encode_segment(body) ].join(".")

      "#{unsigned_token}.#{signature_for(unsigned_token)}"
    end

    def decode(token)
      header_segment, payload_segment, signature_segment = token.to_s.split(".")
      raise DecodeError, "invalid_token" unless header_segment && payload_segment && signature_segment

      unsigned_token = [ header_segment, payload_segment ].join(".")
      expected_signature = signature_for(unsigned_token)
      unless secure_compare(signature_segment, expected_signature)
        raise DecodeError, "invalid_signature"
      end

      header = decode_segment(header_segment)
      raise DecodeError, "unsupported_algorithm" unless header["alg"] == ALGORITHM

      payload = decode_segment(payload_segment)
      raise ExpiredSignature, "expired_token" if payload["exp"].to_i <= Time.current.to_i

      payload
    rescue JSON::ParserError, ArgumentError
      raise DecodeError, "invalid_token"
    end

    private

    def encode_segment(value)
      Base64.urlsafe_encode64(value.to_json, padding: false)
    end

    def decode_segment(value)
      JSON.parse(Base64.urlsafe_decode64(value))
    end

    def signature_for(unsigned_token)
      digest = OpenSSL::HMAC.digest("SHA256", secret, unsigned_token)
      Base64.urlsafe_encode64(digest, padding: false)
    end

    def secure_compare(left, right)
      return false unless left.bytesize == right.bytesize

      ActiveSupport::SecurityUtils.secure_compare(left, right)
    end

    def secret
      ENV["JWT_SECRET"].presence || Rails.application.secret_key_base
    end
  end
end
