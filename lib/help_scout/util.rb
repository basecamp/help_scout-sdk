# frozen_string_literal: true

module HelpScout
  module Util
    # TODO: Consider including in Base
    class << self
      def camelize(term)
        term = term.to_s.split('_').collect(&:capitalize).join
        term[0] = term[0].downcase
        term
      end

      def camelize_keys(source)
        source.each_with_object({}) do |(key, value), results|
          results[camelize(key)] = if value.is_a? Hash
                                     camelize_keys(value)
                                   else
                                     value
                                   end
        end
      end

      def jsonify(term)
        camelize(keyify(term))
      end

      def keyify(term)
        term.to_s.delete('@')
      end

      def map_links(links)
        links.map { |k, v| [k, v[:href]] }.to_h
      end

      def parse_path(path_template, replacements)
        placeholders = Regexp.union(replacements.keys)
        path_template.gsub(placeholders) { |match_text| path_segment(replacements[match_text]) }
      end

      # Percent-encodes a value for use as one path segment, so an ID can't
      # add segments, a query or a fragment. "." and ".." stay legal after
      # encoding, and URI resolution would collapse them, so they're refused.
      def path_segment(value)
        segment = value.to_s
        raise ArgumentError, "invalid path segment: #{segment.inspect}" if ['', '.', '..'].include?(segment)

        segment.b.gsub(/[^A-Za-z0-9\-._~]/n) { |char| format('%%%<byte>02X', byte: char.ord) }
      end

      # The path of a server-supplied link, to be joined to the API base. Its
      # scheme, host, port and query are dropped, so a link can't send the
      # request, and its bearer token, anywhere but the configured base.
      def href_path(href)
        path = URI.parse(href.to_s).path.to_s
        raise ArgumentError, "link has no path: #{href.inspect}" if path.empty?

        path.sub(%r{\A/+}, '/')
      rescue URI::Error
        raise ArgumentError, "invalid link: #{href.inspect}"
      end

      def serialized_value(value, type)
        if value.is_a? Array
          value.map { |v| serialized_value(v, type) }
        else
          value.class < HelpScout::Base ? value.send(type) : value
        end
      end
    end
  end
end
