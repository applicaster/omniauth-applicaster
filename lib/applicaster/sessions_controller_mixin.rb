module Applicaster
  module SessionsControllerMixin
    def new
      Rails.logger.info("New session initiated. Redirecting to /auth/applicaster. IP: #{request.remote_ip}, User Agent: #{request.user_agent}")
      redirect_to "/auth/applicaster"
    end

    # params[:origin] is not logged: it is the page the user came from, with its
    # query, which can carry OAuth parameters such as state or redirect_uri.
    def create
      session[:omniauth_credentials] = omniauth_credentials
      Rails.logger.info("Session created successfully for user. IP: #{request.remote_ip}, User Agent: #{request.user_agent}")

      redirect_to(session.delete(:path_before_login) || '/')
    end

    def destroy
      user_email = current_user.email rescue "Unknown"
      Rails.logger.info("Session destroyed for user: #{user_email}. IP: #{request.remote_ip}, User Agent: #{request.user_agent}")

      reset_session
      redirect_to "/"
    end

    # The failure URL's message, strategy and origin are not logged: anyone can put
    # any text in them, and origin can carry OAuth parameters. The strategy logs the
    # real reason (see OmniAuth::Strategies::Applicaster#fail!).
    def failure
      Rails.logger.error("[Login Failed] - Omniauth failure. IP: #{request.remote_ip}, User Agent: #{request.user_agent}")
      flash[:notice] = "There was a problem logging in"
      redirect_to "/"
    end

    protected

    def omniauth_credentials
      request.env['omniauth.auth'].credentials.to_hash.symbolize_keys
    end
  end
end
