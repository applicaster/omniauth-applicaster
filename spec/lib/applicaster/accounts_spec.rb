RSpec.describe Applicaster::Accounts do
  let(:accounts_service) { Applicaster::Accounts.new }

  describe "::RETRYABLE_STATUS_CODES" do
    it "is [500, 502, 503, 504]" do
      expect(Applicaster::Accounts::RETRYABLE_STATUS_CODES).to eq([500, 502, 503, 504])
    end
  end

  describe ".connection" do
    let(:remote_url) { "https://#{accounts_host}/test.json" }
    let(:request_stub) { stub_request(:get, remote_url) }

    context "with successful response" do
      before do
        request_stub
          .to_return(successful_json_response({key: "val"}))
      end

      it "encodes JSON" do
        expect(connection.get("/test.json").body).to eq("key" => "val")
      end
    end

    context "when server responds with 503" do
      before do
        request_stub
          .to_return(status: 503, body: "")
          .to_return(successful_json_response({}))
      end

      it "retries the request" do
        connection.get("/test.json")

        expect(request_stub).to have_been_requested.twice
      end
    end

    context "when server is not responding" do
      let(:timeout) { 0.1 }
      let(:retries) { 1 }
      let(:max_exec_time) { 1 + timeout + (timeout + 0.05) * retries }

      before do
        @server = TCPServer.new(6969)

        Applicaster::Accounts.configure do |config|
          config.base_url = "http://localhost:6969"
          config.timeout = timeout
          config.retries = retries
        end
      end

      it "times out after 0.1 second with 1 retry" do
        disable_webmock do
          expect {
            begin
              connection.get("/test.json")
            rescue Faraday::TimeoutError
            end
          }.to change { Time.now }.by(a_value < max_exec_time)
        end
      end
    end

    def connection
      Applicaster::Accounts.connection
    end
  end

  describe ".user_from_token" do
    let(:return_value) { Applicaster::Accounts.user_from_token(token) }

    before do
      stub_current_user_requests
    end

    context "when token is valid" do
      let(:token) { "valid-access-token" }

      it "returns an Applicaster::Accounts::User instance" do
        expect(return_value).to be_kind_of(Applicaster::Accounts::User)
      end
    end

    context "when token is invalid" do
      let(:token) { "invalid-access-token" }

      it "returns nil" do
        expect(return_value).to be nil
      end
    end

    context "when request times out" do
      before do
        stub_request(:get, "https://#{accounts_host}/api/v1/users/current.json")
          .with(query: { access_token: "valid-access-token" })
          .to_timeout
      end

      it "raises Faraday::TimeoutError" do
        expect {
          Applicaster::Accounts.user_from_token("valid-access-token")
        }.to raise_error(Faraday::TimeoutError)
      end

      it "raises and logs without the token or the upstream error" do
        captured_log
        error = lookup_error { Applicaster::Accounts.user_from_token("valid-access-token") }

        expect(error.message).to eq("Accounts current user lookup failed")
        expect(error.cause).to be_nil
        expect(captured_log.string).to include("[Login Failed] - Error fetching user (Faraday::TimeoutError")
        expect(captured_log.string).not_to include("valid-access-token")
      end
    end

    context "when Accounts fails" do
      before do
        stub_request(:get, "https://#{accounts_host}/api/v1/users/current.json")
          .with(query: { access_token: "valid-access-token" })
          .to_return(status: 500, body: "upstream body")
      end

      it "raises the same error class with only the status" do
        error = lookup_error { Applicaster::Accounts.user_from_token("valid-access-token") }

        # Faraday 0.17 raises ClientError for 5xx too; the class is kept as raised.
        expect(error).to be_an_instance_of(Faraday::ClientError)
        expect(error.response).to eq(status: 500)
        expect(error.message).not_to include("valid-access-token")
        expect(error.cause).to be_nil
      end
    end

    context "when token is invalid" do
      let(:token) { "invalid-access-token" }

      it "logs the rejection without the token" do
        captured_log
        return_value

        expect(captured_log.string).to include("status=401")
        expect(captured_log.string).not_to include(token)
      end
    end
  end

  describe ".user_by_id_and_token" do
    let(:user_id) { 11 }
    let(:return_value) { Applicaster::Accounts.user_by_id_and_token(user_id, token) }

    context "when token is valid" do
      let(:token) { "valid-access-token" }

      before do
        stub_user_show_request(user_id, token)
      end

      it "returns an Applicaster::Accounts::User instance" do
        expect(return_value).to be_kind_of(Applicaster::Accounts::User)
      end
    end

    context "when token is invalid" do
      let(:token) { "invalid-access-token" }

      before do
        stub_user_show_request_with_invalid_token(user_id, token)
      end

      it "fails with Faraday::ClientError" do
        expect { return_value }.to raise_error(Faraday::ClientError)
      end

      it "raises and logs without the token" do
        captured_log
        error = lookup_error { return_value }

        expect(error.message).to eq("Accounts user lookup failed")
        expect(error.response).to eq(status: 401)
        expect(captured_log.string).to include("status=401")
        expect(captured_log.string).not_to include(token)
      end
    end

    context "when user is not found" do
      let(:token) { "valid-access-token" }

      before do
        stub_request(:get, "https://#{accounts_host}/api/v1/users/#{user_id}.json")
          .with(query: { access_token: token })
          .to_return(status: 404, body: "")
      end

      it "returns nil" do
        expect(return_value).to be nil
      end
    end
   end

  describe ".accounts_from_token" do
    let(:token) { "valid-access-token" }
    let(:return_value)  { Applicaster::Accounts.accounts_from_token(token) }

    before do
      stub_accounts_index_request(token)
    end

    it "returns an array of Applicaster::Accounts::Account" do
      expect(return_value).to be_kind_of(Array)
      expect(return_value.first).to be_kind_of(Applicaster::Accounts::Account)
    end

    context "when Accounts rejects the token" do
      before do
        stub_request(:get, "https://#{accounts_host}/api/v1/accounts.json")
          .with(query: { access_token: token })
          .to_return(status: 401, body: "")
      end

      it "raises and logs without the token" do
        captured_log
        error = lookup_error { return_value }

        expect(error).to be_kind_of(Faraday::ClientError)
        expect(error.message).to eq("Accounts account list failed")
        expect(captured_log.string).to include("Failed to fetch accounts", "status=401")
        expect(captured_log.string).not_to include(token)
      end
    end
  end

  describe ".config" do
    it "returns an Applicaster::Accounts::Configuration" do
      expect(config).to be_kind_of(Applicaster::Accounts::Configuration)
    end

    def config
      Applicaster::Accounts.config
    end
  end

  describe ".configure" do
    it "yields with Applicaster::Accounts.config" do
      expect { |b| configure(&b) }.to yield_with_args(config)
    end

    def configure(&block)
      Applicaster::Accounts.configure(&block)
    end

    def config
      Applicaster::Accounts.config
    end
  end

  describe "#accounts" do
    before do
      stub_client_credentials_request
      stub_accounts_index_request("client-credentials-token")
    end

    it "returns an array of Account objects" do
      expect(return_value).to be_kind_of(Array)
      expect(return_value.size).to eq(2)
      expect(return_value.first).to be_kind_of(Applicaster::Accounts::Account)
    end

    def return_value
      @return_value ||= accounts_service.accounts
    end
  end

  describe "#find_user_by_id" do
    before do
      stub_client_credentials_request
    end

    context "when accounts service returns 200" do
      let(:user_id) { 11 }

      before do
        stub_user_show_request(user_id, "client-credentials-token")
      end

      it "returns User object" do
        expect(accounts_service.find_user_by_id(user_id))
          .to be_kind_of(Applicaster::Accounts::User)
      end
    end

    context "when accounts service returns 404" do
      let(:user_id) { "wrong-id" }

      before do
        stub_request(:get, "https://#{accounts_host}/api/v1/users/#{user_id}.json").
           with(query: { access_token: "client-credentials-token" }).
           to_return(status: 404, body: "")
      end

      it "doesn't raise" do
        expect{ accounts_service.find_user_by_id(user_id) }
          .to_not raise_error
      end
    end
  end

  def lookup_error
    yield
    raise "expected an error"
  rescue Faraday::Error => e
    e
  end

  def stub_accounts_index_request(token)
    stub_request(:get, "https://#{accounts_host}/api/v1/accounts.json").
       with(query: { access_token: token }).
       to_return(successful_json_response(mock_accounts_response))
  end

  def mock_accounts_response
    [
      {
        id: "1-account-1",
        name: "Account 1",
      },
      {
        id: "2-account-2",
        name: "Account 2",
      },
    ]
  end
end
