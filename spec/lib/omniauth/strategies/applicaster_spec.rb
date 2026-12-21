RSpec.describe OmniAuth::Strategies::Applicaster do
  let(:strategy) { described_class.new(->(_env) { [200, {}, []] }) }
  let(:env) { {} }
  let(:log) { StringIO.new }
  let(:upstream) { RuntimeError.new("error_description with secret-token") }

  before do
    strategy.instance_variable_set(:@env, env)
    @logger = OmniAuth.config.logger
    @on_failure = OmniAuth.config.on_failure
    OmniAuth.config.logger = Logger.new(log)
  end

  after do
    OmniAuth.config.logger = @logger
    OmniAuth.config.on_failure = @on_failure
  end

  describe "#fail!" do
    it "keeps the upstream message out of the log and the env, and calls on_failure" do
      OmniAuth.config.on_failure = ->(_env) { [302, { "Location" => "/auth/failure" }, []] }

      result = strategy.fail!(:invalid_credentials, upstream)

      expect(result).to eq([302, { "Location" => "/auth/failure" }, []])
      expect(env["omniauth.error.type"]).to eq(:invalid_credentials)
      expect(env["omniauth.error"].message).to eq("Applicaster sign-in failed (RuntimeError)")
      expect(log.string).to include("invalid_credentials", "RuntimeError")
      expect(log.string).not_to include("secret-token")
    end

    it "logs the reason when there is no exception" do
      OmniAuth.config.on_failure = ->(_env) { [302, {}, []] }

      strategy.fail!(:csrf_detected)

      expect(env["omniauth.error"]).to be_nil
      expect(log.string).to include("csrf_detected")
    end

    it "passes on a reason from the callback URL only if it is a known error code" do
      OmniAuth.config.on_failure = ->(_env) { [302, {}, []] }

      strategy.fail!("access_denied", upstream)
      expect(env["omniauth.error.type"]).to eq(:access_denied)

      ["text from the url\nsecret-token", "secret_access_token"].each do |reason|
        strategy.fail!(reason, upstream)
        expect(env["omniauth.error.type"]).to eq(:unknown_error)
      end
      expect(log.string).to include("access_denied", "unknown_error")
      expect(log.string).not_to include("text from the url", "secret-token", "secret_access_token")
    end

    it "raises without the upstream error as its cause when OmniAuth raises the failure" do
      OmniAuth.config.on_failure = ->(failed_env) { raise failed_env["omniauth.error"] }

      raised = begin
        begin
          raise upstream
        rescue RuntimeError => e
          strategy.fail!(:invalid_credentials, e)
        end
      rescue OmniAuth::Error => e
        e
      end

      expect(raised.message).to eq("Applicaster sign-in failed (RuntimeError)")
      expect(raised.cause).to be_nil
      expect(env["omniauth.error"]).to equal(raised)
    end
  end
end
