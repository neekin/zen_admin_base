module ApplicationCable
  class Connection < ActionCable::Connection::Base
    identified_by :current_user

    def connect
      self.current_user = find_verified_user
    end

    private

    def find_verified_user
      user_id = session_user_id
      reject_unauthorized_connection if user_id.blank?

      verified_user = User.find_by(id: user_id)
      return verified_user if verified_user&.active_for_authentication?

      reject_unauthorized_connection
    end

    def session_user_id
      session_key = Rails.application.config.session_options.fetch(:key)
      session_data = cookies.encrypted[session_key]
      return if session_data.blank?

      session_data.with_indifferent_access[:user_id]
    rescue StandardError
      nil
    end
  end
end
