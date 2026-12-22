RSpec.describe Applicaster::AuthHelpers do
  let(:dummy_class) { Class.new(DummyController) { include Applicaster::AuthHelpers } }
  let(:controller) { dummy_class.new }
  let(:request) do
    double("request", get?: true, remote_ip: "203.0.113.7", user_agent: "Spec Agent", path: "/current")
  end

  before do
    allow(controller).to receive(:session).and_return(session)
    allow(controller).to receive(:request) { request }

    stub_current_user_requests
  end

  describe "#current_user" do
    context "when token in session is valid" do
      it "returns current_user" do
        expect(controller.current_user.id).to eq("123")
      end

      it "memoizes value" do
        expect(Applicaster::Accounts).to receive(:user_from_token)
          .once
          .and_call_original

        controller.current_user
        controller.current_user
      end
    end

    context "when token in session is invalid" do
      it "removes token from session" do
        controller.current_user

        expect(controller.session).to_not have_key(:omniauth_credentials)
      end

      it "logs the rejection without the token" do
        captured_log
        controller.current_user

        expect(captured_log.string).to include("Unauthorized access attempt detected", "status=401")
        expect(captured_log.string).not_to include("invalid-access-token")
      end

      def session
        super.tap do |session|
          session[:omniauth_credentials][:token] = "invalid-access-token"
        end
      end
    end

    context "when Accounts does not answer" do
      let!(:lookup) do
        stub_request(:get, "https://#{accounts_host}/api/v1/users/current.json")
          .with(query: { access_token: "valid-access-token" })
          .to_timeout
      end

      it "returns nil after a single lookup, without logging the token" do
        captured_log

        expect(controller.current_user).to be nil
        # The first attempt and its two retries. Logging the failure used to call
        # current_user, which started the lookup again for as long as it failed.
        expect(lookup).to have_been_requested.times(3)
        expect(captured_log.string).to include("[User Fetch Failed]", "Faraday::TimeoutError", "Requested Path: /current")
        expect(captured_log.string).not_to include("valid-access-token")
      end
    end
  end

  describe "#user_signed_in?" do
    context "when current_user is truthy" do
      before do
        allow(controller).to receive(:current_user).and_return({})
      end

      it "returns true" do
        expect(controller.user_signed_in?).to be true
      end
    end

    context "when current_user is nil" do
      before do
        allow(controller).to receive(:current_user).and_return(nil)
      end

      it "returns false" do
        expect(controller.user_signed_in?).to be false
      end
    end
  end

  describe "#authenticate_user!" do
    context "when current_user is truthy" do
      before do
        allow(controller).to receive(:current_user).and_return({})
      end

      it "does not redirect" do
        expect(controller).to_not receive(:redirect_to)
        controller.authenticate_user!
      end
    end

    context "when current_user is nil" do
      before do
        allow(controller).to receive(:current_user).and_return(nil)
        allow(request).to receive(:fullpath).and_return("/current")
      end

      it "redirects to '/auth/applicaster'" do
        expect(controller).to receive(:redirect_to).with("/auth/applicaster")
        controller.authenticate_user!
      end

      it "logs the path without its query, and does not look the user up again" do
        allow(request).to receive(:fullpath).and_return("/mcp/authorize?state=secret-state")
        allow(request).to receive(:path).and_return("/mcp/authorize")
        captured_log

        controller.authenticate_user!

        expect(controller).to have_received(:current_user).once
        expect(captured_log.string).to include("Requested Path: /mcp/authorize.", "203.0.113.7")
        expect(captured_log.string).not_to include("secret-state")
      end

      it "saves the path of the current request" do
        controller.authenticate_user!

        expect(controller.session[:path_before_login]).to eq("/current")
      end

      context "when request is not GET" do
        before do
          allow(request).to receive(:get?) { false }
          allow(request).to receive(:referrer) { "/referrer" }
        end

        it "redirects to the referrer of the request" do
          controller.authenticate_user!
          expect(controller.session[:path_before_login]).to eq("/referrer")
        end
      end
    end
  end

  describe "#current_access_token" do
    it "returns access token" do
      expect(controller.current_access_token).to eq(
        session[:omniauth_credentials][:token]
      )
    end

    context "when session has no omniauth_credentials" do
      it "returns nil" do
        expect(controller.current_access_token).to be nil
      end

      def session
        {}
      end
    end

    context "when hash in session has string keys" do
      it "returns access token" do
        expect(controller.current_access_token).to eq("access-token")
      end

      def session
        {
          omniauth_credentials: {
            "token" => "access-token"
          }
        }
      end
    end
  end

  def session
    {
      omniauth_credentials: {
        token: "valid-access-token"
      }
    }
  end
end
