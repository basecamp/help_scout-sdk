# frozen_string_literal: true

module HelpScout
  class API
    class BadRequest < StandardError; end
    class NotAuthorized < StandardError; end
    class NotFound < StandardError; end
    class InternalError < StandardError; end
    class ThrottleLimitReached < StandardError
      attr_reader :retry_after

      def initialize(message = nil, retry_after: nil)
        super(message)
        @retry_after = retry_after
      end
    end

    BASE_URL = 'https://api.helpscout.net/v2/'
    MAX_ERROR_MESSAGE_BYTES = 500
    REDACTED = '[REDACTED]'

    class << self
      # The text of an error response, fit for an exception message: credentials
      # this process holds are redacted and the result is cut to 500 bytes, so a
      # large or echoing error body doesn't land whole in an exception tracker.
      def error_message(value)
        return if value.nil?

        message = value.to_s.dup
        token = HelpScout.access_token
        [token.respond_to?(:value) ? token.value : token, HelpScout.app_secret].each do |secret|
          message = message.gsub(secret.to_s, REDACTED) if secret.to_s.length >= 8
        end
        truncate(message)
      end

      # Faraday sends an absolute URL, or one it resolves off the base origin,
      # with the connection's bearer token. Refuse any path that doesn't resolve
      # on BASE_URL's scheme, host and port.
      def ensure_same_origin!(connection, path)
        url = connection.build_exclusive_url(path)
        base = URI.parse(BASE_URL)
        return if [url.scheme, url.host, url.port] == [base.scheme, base.host, base.port]

        raise ArgumentError, "refusing a request off the API origin (#{url.scheme}://#{url.host}:#{url.port})"
      end

      private

      def truncate(message)
        return message if message.bytesize <= MAX_ERROR_MESSAGE_BYTES

        "#{message.byteslice(0, MAX_ERROR_MESSAGE_BYTES - 3).scrub('')}..."
      end
    end

    attr_accessor :access_token

    def get(path, params = {})
      send_request(:get, path, params)
    end

    def patch(path, params)
      send_request(:patch, path, params)
    end

    def post(path, params)
      send_request(:post, path, params)
    end

    def put(path, params)
      send_request(:put, path, params)
    end

    private

    def handle_response(result) # rubocop:disable Metrics/AbcSize, Metrics/MethodLength
      if (200...300).include? result.status
        HelpScout::Response.new(result)
      else
        case result.status
        when 400 then raise BadRequest, error_message(body_field(result, 'validationErrors'))
        when 401 then raise NotAuthorized, error_message(body_field(result, 'error_description'))
        when 404 then raise NotFound, 'Resource Not Found'
        when 429 then raise ThrottleLimitReached.new(error_message(body_field(result, 'error')),
                                                     retry_after: retry_after(result))
        else raise InternalError, error_message(result.body)
        end
      end
    end

    # A field of a JSON error body, or the body itself when it isn't JSON (a
    # proxy's HTML 502, say).
    def body_field(result, key)
      result.body.is_a?(Hash) ? result.body[key] : result.body
    end

    def error_message(value)
      self.class.error_message(value)
    end

    def retry_after(result)
      value = result.headers && result.headers['Retry-After']
      value && Integer(value, exception: false)
    end

    def new_connection
      HelpScout::API::Client.new.connection
    end

    def request(action, path, params)
      connection = new_connection
      self.class.ensure_same_origin!(connection, path)
      connection.send(action, path, params.compact)
    end

    def send_request(action, path, params)
      response = request(action, path, params)

      if response.status == 401
        access_token&.invalidate!
        response = request(action, path, params)
      end

      handle_response(response)
    end
  end
end
