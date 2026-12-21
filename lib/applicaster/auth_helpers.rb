module Applicaster
  module AuthHelpers
    def current_user
      @current_user ||= user_from_session
    end

    def user_signed_in?
      !current_user.nil?
    end

    def authenticate_user!
      unless current_user
        log_unauthorized_access
        store_location!
        redirect_to '/auth/applicaster'
      end
    end

    def current_access_token
      if credentials = session[:omniauth_credentials]
        credentials[:token] || credentials["token"]
      end
    end

    protected

    def store_location!
      session[:path_before_login] = if request.get?
        request.fullpath
      else
        request.referrer
      end
    end

    def clear_omniauth_credentials
      session.delete(:omniauth_credentials)
    end

    def user_from_session
      return nil unless current_access_token

      Applicaster::Accounts.user_from_token(current_access_token).tap do |user|
        clear_omniauth_credentials unless user
      end
    rescue Faraday::ClientError => e
      log_failed_user_fetch(e)
      nil
    end

    # Called when current_user is nil. Calling current_user again here would send
    # another request to Accounts. The path is logged without its query string,
    # which can carry OAuth parameters such as state, redirect_uri or a token.
    def log_unauthorized_access
      Rails.logger.error(
        "[Unauthorized Access Attempt] - IP: #{request.remote_ip}, User Agent: #{request.user_agent}, " \
        "Requested Path: #{request.path}. Redirecting to '/auth/applicaster'."
      )
    end

    # Called from inside the user lookup: calling current_user here would start the
    # lookup again and, while Accounts keeps failing, end up back here without limit.
    # The exception message is not logged: it can contain the access token.
    def log_failed_user_fetch(exception)
      Rails.logger.error(
        "[User Fetch Failed] - IP: #{request.remote_ip}, User Agent: #{request.user_agent}, " \
        "Requested Path: #{request.path}. Error: #{Applicaster::Accounts.error_summary(exception)}"
      )
    end
  end
end

