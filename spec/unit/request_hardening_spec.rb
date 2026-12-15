# frozen_string_literal: true

require 'active_support/cache/memory_store'

RSpec.describe 'Request hardening' do
  let(:json) { { 'Content-Type' => 'application/json' } }
  let(:empty_list) { { _embedded: { fields: [] } }.to_json }

  describe 'server-supplied links' do
    let(:mailbox) { HelpScout::Mailbox.new(id: 1, _links: { fields: { href: href } }) }

    before do
      stub_request(:get, 'https://api.helpscout.net/v2/mailboxes/1/fields/')
        .to_return(body: empty_list, headers: json)
    end

    shared_examples 'stays on the API origin' do
      it 'requests only the path of the link, on the API origin' do
        mailbox.fields

        expect(a_request(:get, 'https://api.helpscout.net/v2/mailboxes/1/fields/')).to have_been_made.once
        expect(a_request(:any, /evil\.example/)).not_to have_been_made
      end
    end

    context 'when Mailbox#fields gets an https link on another host' do
      let(:href) { 'https://evil.example/v2/mailboxes/1/fields/?token=1' }

      include_examples 'stays on the API origin'
    end

    context 'when Mailbox#fields gets an http link on another host' do
      let(:href) { 'http://evil.example:8080/v2/mailboxes/1/fields/' }

      include_examples 'stays on the API origin'
    end

    context 'when Mailbox#fields gets an API link whose path names another host' do
      let(:href) { 'https://api.helpscout.net//evil.example/v2/mailboxes/1/fields/' }

      it 'keeps the request on the API origin' do
        stub_request(:get, 'https://api.helpscout.net/evil.example/v2/mailboxes/1/fields/')
          .to_return(body: empty_list, headers: json)

        mailbox.fields

        expect(a_request(:get, 'https://api.helpscout.net/evil.example/v2/mailboxes/1/fields/')).to have_been_made
        expect(a_request(:any, %r{\Ahttps?://evil\.example})).not_to have_been_made
      end
    end

    it 'refuses a link with no path' do
      mailbox = HelpScout::Mailbox.new(id: 1, _links: { fields: { href: 'mailto:someone' } })

      expect { mailbox.fields }.to raise_error(ArgumentError)
    end

    let(:evil_conversation) { 'https://evil.example/v2/conversations/9' }

    it 'keeps Conversation#update on the API origin' do
      stub_request(:patch, 'https://api.helpscout.net/v2/conversations/9').to_return(status: 204)
      conversation = HelpScout::Conversation.new(id: 9, _links: { self: { href: evil_conversation } })

      conversation.update('replace', '/subject', 'x')

      expect(a_request(:patch, 'https://api.helpscout.net/v2/conversations/9')).to have_been_made
    end

    it 'keeps Conversation#update_tags on the API origin' do
      stub_request(:put, 'https://api.helpscout.net/v2/conversations/9/tags').to_return(status: 204)
      conversation = HelpScout::Conversation.new(id: 9, _links: { self: { href: evil_conversation } })

      conversation.update_tags(%w[a])

      expect(a_request(:put, 'https://api.helpscout.net/v2/conversations/9/tags')).to have_been_made
    end

    it 'keeps Customer#update_email on the API origin and encodes the email id' do
      stub_request(:put, 'https://api.helpscout.net/v2/customers/3/emails/7%2F..%2F8').to_return(status: 204)
      customer = HelpScout::Customer.new(id: 3, _links: { self: { href: 'https://evil.example/v2/customers/3' } })

      customer.update_email('7/../8', 'new@example.com')

      expect(a_request(:put, 'https://api.helpscout.net/v2/customers/3/emails/7%2F..%2F8')).to have_been_made
    end
  end

  describe 'HelpScout::API' do
    %w[https://evil.example/x http://api.helpscout.net/v2/x https://api.helpscout.net:8443/v2/x].each do |url|
      it "refuses to send a request to #{url}" do
        expect { HelpScout.api.get(url) }.to raise_error(ArgumentError, /off the API origin/)
        expect(a_request(:any, /.*/).with { |req| req.uri.path != '/v2/oauth2/token' }).not_to have_been_made
      end
    end
  end

  describe 'IDs in paths' do
    it 'encodes an ID passed to .get as one path segment' do
      stub_request(:get, 'https://api.helpscout.net/v2/customers/1%2F..%2Fusers%3Fx%23y')
        .to_return(body: { _links: {} }.to_json, headers: json)

      HelpScout::Customer.get('1/../users?x#y')

      expect(a_request(:get, 'https://api.helpscout.net/v2/customers/1%2F..%2Fusers%3Fx%23y')).to have_been_made
    end

    %w[. ..].push('').each do |id|
      it "refuses #{id.inspect} as an ID" do
        expect { HelpScout::Customer.get(id) }.to raise_error(ArgumentError, /invalid path segment/)
      end
    end

    it 'encodes the mailbox ID in the conversation list query' do
      stub_request(:get, 'https://api.helpscout.net/v2/conversations?mailbox=1%26status%3Dall')
        .to_return(body: { _embedded: { conversations: [] } }.to_json, headers: json)

      HelpScout::Conversation.list(id: '1&status=all')

      expect(a_request(:get, 'https://api.helpscout.net/v2/conversations?mailbox=1%26status%3Dall')).to have_been_made
    end

    it 'encodes the IDs of thread paths' do
      stub_request(:get, 'https://api.helpscout.net/v2/conversations/1%2F2/threads')
        .to_return(body: { _embedded: { threads: [] } }.to_json, headers: json)
      stub_request(:post, 'https://api.helpscout.net/v2/conversations/1%2F2/re%2Fply').to_return(status: 201)
      stub_request(:patch, 'https://api.helpscout.net/v2/conversations/1%2F2/threads/3%3F').to_return(status: 204)

      HelpScout::Thread.list('1/2')
      HelpScout::Thread.create('1/2', 're/ply', text: 'x')
      HelpScout::Thread.new(id: '3?', conversation_id: '1/2').update('replace', '/text', 'x')

      expect(a_request(:get, 'https://api.helpscout.net/v2/conversations/1%2F2/threads')).to have_been_made
      expect(a_request(:post, 'https://api.helpscout.net/v2/conversations/1%2F2/re%2Fply')).to have_been_made
      expect(a_request(:patch, 'https://api.helpscout.net/v2/conversations/1%2F2/threads/3%3F')).to have_been_made
    end

    it 'encodes the IDs of attachment and folder paths' do
      stub_request(:post, 'https://api.helpscout.net/v2/conversations/1%2F2/threads/3%23/attachments')
        .to_return(status: 201)
      stub_request(:get, 'https://api.helpscout.net/v2/mailboxes/..%2Fusers/folders')
        .to_return(body: { _embedded: { folders: [] } }.to_json, headers: json)

      HelpScout::Attachment.create('1/2', '3#', file_name: 'a.txt')
      HelpScout::Folder.list(id: '../users')

      expect(a_request(:post, 'https://api.helpscout.net/v2/conversations/1%2F2/threads/3%23/attachments'))
        .to have_been_made
      expect(a_request(:get, 'https://api.helpscout.net/v2/mailboxes/..%2Fusers/folders')).to have_been_made
    end
  end

  describe 'token cache key' do
    let(:configuration) { HelpScout::Configuration.new }

    it 'is scoped to the app id, read when used' do
      configuration.app_id = 'first-app'
      first = configuration.token_cache_key
      configuration.app_id = 'second-app'

      expect(configuration.token_cache_key).not_to eq first
      expect(configuration.token_cache_key).to start_with('help_scout_token_cache:')
    end

    it 'keeps two apps sharing a backend from reading each other\'s token' do
      backend = ActiveSupport::Cache::MemoryStore.new
      token = HelpScout::API::AccessToken.new(access_token: 'first-apps-token', expires_in: 7200)

      with_config(token_cache: backend, app_id: 'first-app') do
        HelpScout::API::AccessToken::Cache.new.fetch_token { token }
      end

      with_config(token_cache: backend, app_id: 'second-app') do
        cached = HelpScout::API::AccessToken::Cache.new.fetch_token do
          HelpScout::API::AccessToken.new(access_token: 'second-apps-token', expires_in: 7200)
        end

        expect(cached.value).to eq 'second-apps-token'
      end
    end

    it 'uses a key set explicitly as given' do
      configuration.token_cache_key = 'my-own-key'

      expect(configuration.token_cache_key).to eq 'my-own-key'
    end

    it 'is off when set to nil' do
      configuration.token_cache_key = nil

      expect(configuration.token_cache_key).to be_nil
    end
  end

  describe 'error messages' do
    subject { HelpScout.api.get('mailboxes') }

    it 'cuts a long error body to 500 bytes' do
      stub_request(:get, api_path('mailboxes'))
        .to_return(status: 500, body: { error: 'x' * 5000 }.to_json, headers: json)

      expect { subject }.to raise_error(HelpScout::API::InternalError) do |error|
        expect(error.message.bytesize).to be <= 500
        expect(error.message).to end_with('...')
      end
    end

    it 'never cuts a multibyte character in half' do
      stub_request(:get, api_path('mailboxes')).to_return(status: 500, body: 'é' * 1000)

      expect { subject }.to raise_error(HelpScout::API::InternalError) do |error|
        expect(error.message).to be_valid_encoding
      end
    end

    it 'redacts the access token and app secret from an error body' do
      with_config(app_secret: 'the-app-secret-value') do
        HelpScout.api.access_token = HelpScout::API::AccessToken.new(access_token: 'the-bearer-token-value')
        stub_request(:get, api_path('mailboxes')).to_return(
          status: 500,
          body: { echo: 'Bearer the-bearer-token-value', secret: 'the-app-secret-value' }.to_json,
          headers: json
        )

        expect { subject }.to raise_error(HelpScout::API::InternalError) do |error|
          expect(error.message).not_to include('the-bearer-token-value')
          expect(error.message).not_to include('the-app-secret-value')
          expect(error.message).to include('[REDACTED]')
        end
      end
    end

    {
      400 => HelpScout::API::BadRequest,
      401 => HelpScout::API::NotAuthorized,
      429 => HelpScout::API::ThrottleLimitReached
    }.each do |status, error_class|
      it "raises #{error_class} with a capped message when a #{status} body isn't JSON" do
        stub_request(:get, api_path('mailboxes')).to_return(status: status, body: "<html>#{'x' * 5000}</html>")
        allow(HelpScout::API::AccessToken).to receive(:refresh!)

        expect { subject }.to raise_error(error_class) do |error|
          expect(error.message.bytesize).to be <= 500
        end
      end
    end

    it 'raises ThrottleLimitReached with a capped message when the token request is throttled without JSON' do
      stub_request(:post, 'https://api.helpscout.net/v2/oauth2/token')
        .to_return(status: 429, body: "<html>#{'x' * 5000}</html>")

      expect { HelpScout::API::AccessToken::Request.new.execute }
        .to raise_error(HelpScout::API::ThrottleLimitReached) do |error|
          expect(error.message.bytesize).to be <= 500
        end
    end
  end

  describe 'HelpScout::API::AccessToken#inspect' do
    it 'does not show the token' do
      token = HelpScout::API::AccessToken.new(access_token: 'the-bearer-token-value', expires_in: 60)

      expect(token.inspect).not_to include('the-bearer-token-value')
      expect(token.inspect).to include('[REDACTED]')
    end
  end

  describe 'gemspec' do
    let(:requirement) do
      dependencies = Gem::Specification.load('help_scout-sdk.gemspec').runtime_dependencies
      dependencies.find { |d| d.name == 'faraday' }.requirement
    end

    it 'requires a Faraday past the host-override and nested-params advisories' do
      expect(requirement).not_to be_satisfied_by(Gem::Version.new('2.14.2'))
    end

    # 2.14.3 passes JSON.parse its options positionally, which json 3 refuses,
    # so every JSON response raises Faraday::ParsingError.
    it 'requires a Faraday whose JSON middleware works with json 3' do
      expect(requirement).not_to be_satisfied_by(Gem::Version.new('2.14.3'))
      expect(requirement).to be_satisfied_by(Gem::Version.new('2.15.0'))
    end
  end
end
