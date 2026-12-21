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

      # An OAuth error code such as access_denied or invalid_credentials.
      SAFE_FAILURE_REASON = /\A[a-z_]{1,40}\z/

      # OmniAuth logs the reason and the exception's message, and keeps both in the env.
      # From OAuth2 that message is the provider's reply, and on a callback error it is
      # error_description, taken from the callback URL; the reason can be that URL's
      # error parameter. Pass OmniAuth a reason only if it looks like an error code, and
      # an error that names only the upstream class.
      def fail!(message_key, exception = nil)
        reason = SAFE_FAILURE_REASON.match?(message_key.to_s) ? message_key : :unknown_error
        safe_error = exception && ::OmniAuth::Error.new("Applicaster sign-in failed (#{exception.class})")
        super(reason, safe_error)
      rescue ::OmniAuth::Error => e
        raise unless e.equal?(safe_error)

        # In development OmniAuth raises the failure inside the rescue of the upstream
        # error, which Ruby attaches as its cause. Re-raising the same object keeps that
        # cause, so raise a fresh error without one.
        raise ::OmniAuth::Error.new(e.message), cause: nil
      end
    end
  end
end
