RSpec.describe Applicaster::SessionsControllerMixin do
  let(:dummy_class) do
    Class.new(DummyController) do
      include Applicaster::SessionsControllerMixin
      attr_accessor :flash
    end
  end
  let(:controller) { dummy_class.new }
  let(:session) { {} }
  let(:credentials) { double("credentials", to_hash: double(symbolize_keys: { token: "access-token" })) }
  let(:request) do
    double("request", remote_ip: "203.0.113.7", user_agent: "Spec Agent",
                      env: { "omniauth.auth" => double("auth", credentials: credentials) })
  end
  let(:params) do
    { origin: "/mcp/authorize?state=secret-state", message: "text-from-the-url", strategy: "applicaster" }
  end

  before do
    allow(controller).to receive(:request).and_return(request)
    allow(controller).to receive(:params).and_return(params)
    allow(controller).to receive(:session).and_return(session)
    controller.flash = {}
    captured_log
  end

  describe "#create" do
    it "stores the credentials and redirects to the saved path" do
      session[:path_before_login] = "/apps"
      expect(controller).to receive(:redirect_to).with("/apps")

      controller.create

      expect(session).to eq(omniauth_credentials: { token: "access-token" })
    end

    it "does not log the origin, which can carry OAuth parameters" do
      allow(controller).to receive(:redirect_to)

      controller.create

      expect(captured_log.string).to include("Session created successfully", "203.0.113.7")
      expect(captured_log.string).not_to include("secret-state", "access-token")
    end
  end

  describe "#failure" do
    it "redirects home with a notice and logs none of the failure URL's parameters" do
      expect(controller).to receive(:redirect_to).with("/")

      controller.failure

      expect(controller.flash[:notice]).to eq("There was a problem logging in")
      expect(captured_log.string).to include("[Login Failed] - Omniauth failure", "203.0.113.7")
      expect(captured_log.string).not_to include("text-from-the-url", "secret-state")
    end
  end
end
