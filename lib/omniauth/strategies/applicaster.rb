require "omniauth-oauth2"
require "applicaster/accounts"

module OmniAuth
  module Strategies
    class Applicaster < OmniAuth::Strategies::OAuth2
      option :name, :applicaster

      uid { raw_info["id"] }

      info do
        {
          name: raw_info["name"],
          email: raw_info["email"],
          admin: raw_info["admin"],
          account_id: raw_info["account_id"],
          global_roles: raw_info["global_roles"],
          permissions: raw_info["permissions"],
        }
      end

      def raw_info
        @raw_info ||= access_token.get('/api/v1/users/current.json').parsed
      end

      def client
        ::Applicaster::Accounts.oauth_client
      end

      def callback_url
        full_host + script_name + callback_path
      end

      # The reasons OmniAuth and omniauth-oauth2 give, and the OAuth 2.0 authorization
      # error codes (RFC 6749, section 4.1.2.1).
      KNOWN_FAILURE_REASONS = %w(
        csrf_detected invalid_credentials timeout failed_to_connect authenticity_error
        invalid_request unauthorized_client access_denied unsupported_response_type
        invalid_scope server_error temporarily_unavailable
      ).freeze

      # OmniAuth logs the reason and the exception's message, and keeps both in the env.
      # From OAuth2 that message is the provider's reply, and on a callback error it is
      # error_description, taken from the callback URL; the reason can be that URL's
      # error parameter. Pass OmniAuth only a known reason, and an error that names
      # only the upstream class.
      def fail!(message_key, exception = nil)
        reason = KNOWN_FAILURE_REASONS.include?(message_key.to_s) ? message_key : :unknown_error
        safe_error = exception && ::OmniAuth::Error.new("Applicaster sign-in failed (#{exception.class})")
        super(reason, safe_error)
      rescue ::OmniAuth::Error => e
        raise unless e.equal?(safe_error)

        # In development OmniAuth raises the failure inside the rescue of the upstream
        # error, which Ruby attaches as its cause, also on the object kept in the env.
        # Replace that object and raise a fresh error without a cause.
        env["omniauth.error"] = ::OmniAuth::Error.new(e.message)
        raise env["omniauth.error"], cause: nil
      end
    end
  end
end
