require "faraday"
require "faraday_middleware"
require "virtus"

module Applicaster
  class Accounts
    autoload :Account, "applicaster/accounts/account"
    autoload :Configuration, "applicaster/accounts/configuration"
    autoload :Permission, "applicaster/accounts/permission"
    autoload :User, "applicaster/accounts/user"

    RETRYABLE_STATUS_CODES = [500, 502, 503, 504]

    class << self
      def connection(options = {})
        conn_opts = {
          url: config.base_url,
          request: { timeout: config.timeout }
        }

        Faraday.new(conn_opts) do |conn|
          if options[:token]
            conn.request :oauth2, options[:token], token_type: "param"
          end

          conn.request :json
          conn.request :retry,
            max: config.retries,
            interval: 0.05,
            backoff_factor: 2,
            exceptions: [Faraday::ClientError, Faraday::TimeoutError, Faraday::ConnectionFailed],
            methods: [],
            retry_if: ->(env, exception) {
              env[:method] == :get &&
                (exception.is_a?(Faraday::TimeoutError) ||
                 RETRYABLE_STATUS_CODES.include?(env[:status]))
            }


          conn.response :json, content_type: /\bjson$/
          conn.response :raise_error
          # conn.response :logger, Rails.logger
          # conn.response :logger, Logger.new(STDOUT)
          conn.adapter config.faraday_adapter
        end
      end

      def current_request
        config.request_proc.call if config.request_proc
      end

      # Never pass a token or an upstream error message here: both can carry credentials.
      def log_with_request_context(message)
        request = current_request
        log_message = "#{message}, IP: #{request&.remote_ip}, User Agent: #{request&.user_agent}"

        Rails.logger.error(log_message)
      end

      # The exception class and HTTP status only. A Faraday error message and its
      # response can contain the request URL, which carries the access token.
      def error_summary(error)
        "#{error.class}, status=#{error_status(error) || 'unavailable'}"
      end

      def error_status(error)
        response = error.respond_to?(:response) ? error.response : nil
        response.is_a?(Hash) ? response[:status] : response&.status
      end

      def user_from_token(token)
        Applicaster::Accounts::User.new(
          connection(token: token)
            .get("/api/v1/users/current.json")
            .body
        )
      rescue Faraday::Error => e
        if error_status(e) == 401
          log_with_request_context("[Login Failed] - Unauthorized access attempt detected (#{error_summary(e)})")
          return nil
        end

        log_with_request_context("[Login Failed] - Error fetching user (#{error_summary(e)})")
        raise_safe_error("current user lookup", e)
      end

      def user_by_id_and_token(id, token)
        Applicaster::Accounts::User.new(
          connection(token: token)
            .get("/api/v1/users/#{id}.json")
            .body
        )
      rescue Faraday::Error => e
        if e.is_a?(Faraday::ResourceNotFound)
          log_with_request_context("[Login Failed] - User not found. ID: #{id}")
          return nil
        end

        log_with_request_context("[Login Failed] - Error fetching user by ID (#{error_summary(e)})")
        raise_safe_error("user lookup", e)
      end

      def accounts_from_token(token)
        connection(token: token)
          .get("/api/v1/accounts.json")
          .body
          .map {|a| Account.new(a) }
      rescue Faraday::Error => e
        Rails.logger.error("Failed to fetch accounts (#{error_summary(e)})")
        raise_safe_error("account list", e)
      end

      # Raises an error of the same class, so callers rescue it as before, carrying
      # only the status: no message, response body, request or wrapped cause.
      def raise_safe_error(operation, error)
        raise error.class.new("Accounts #{operation} failed", { status: error_status(error) }), cause: nil
      end

      def config
        @config ||= Configuration.new
      end

      def configure
        yield config
      end

      def oauth_client(config = config())
        ::OAuth2::Client.new(
          config.client_id,
          config.client_secret,
          site: config.base_url,
          authorize_url: "/oauth/authorize",
          auth_scheme: :basic_auth,
          )
      end
    end

    def user_data_from_omniauth(omniauth_credentials)
      access_token(omniauth_credentials).get("/api/v1/users/current.json").parsed
    rescue Faraday::ClientError => e
      self.class.log_with_request_context(
        "[Login Failed] - Failed to fetch user data from Omniauth (#{self.class.error_summary(e)})"
      )
      raise
    end

    def accounts
      self.class.accounts_from_token(client_credentials_token.token)
    end

    def find_user_by_id(id)
      Rails.logger.info("Finding user by ID: #{id}")
      self.class.user_by_id_and_token(id, client_credentials_token.token)
    rescue Faraday::ResourceNotFound
      Rails.logger.error("[Login Failed] - User not found by ID: #{id}")
      nil
    end

    def connection(*args)
      self.class.connection(*args)
    end

    protected

    def client_credentials_token
      @client_credentials_token ||= self.class.oauth_client
        .client_credentials
        .get_token
    rescue OAuth2::Error => e
      # The OAuth2 error message is the token endpoint's response body.
      self.class.log_with_request_context(
        "[Login Failed] - Failed to get client credentials token (#{e.class}, status=#{e.response&.status})"
      )
      raise
    end
  end
end
