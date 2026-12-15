# frozen_string_literal: true

require 'digest'

module HelpScout
  class Configuration
    attr_accessor :app_id, :app_secret, :default_mailbox, :token_cache
    attr_writer :token_cache_key

    DEFAULT_CACHE_KEY = 'help_scout_token_cache'

    # A key set explicitly (nil included, which turns the cache off) is used as
    # given. Otherwise the key is scoped to this app's client id and the API
    # base, computed when read, so two apps sharing one cache backend never read
    # each other's token.
    def token_cache_key
      return @token_cache_key if defined?(@token_cache_key)

      scope = Digest::SHA256.hexdigest([app_id, HelpScout::API::BASE_URL].join("\n"))
      "#{DEFAULT_CACHE_KEY}:#{scope}"
    end
  end
end
