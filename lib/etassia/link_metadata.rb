# frozen_string_literal: true

module Etassia
  # Normalises Mermaid link actions (`click` / `link` statements) into the
  # href, tooltip and target the SVG anchor needs.
  module LinkMetadata
    module_function

    # Parse a Mermaid link action, either a raw `click` action
    # (`href "url" "tooltip" _blank`, `"url" "tooltip" _self`) or the tail of
    # a class `link` statement (`"url" "tooltip"`). Returns nil for callbacks.
    #
    # @param text [String]
    # @return [Array(String, String | nil, String | nil), nil]
    def parse_action(text)
      tokens = tokens(text.to_s.strip)
      return if tokens.empty?

      if tokens.first == ["word", "href"]
        parse_link_tokens(tokens.drop(1))
      elsif tokens.first == ["word", "call"]
        nil
      elsif tokens.first.first == "quoted"
        parse_link_tokens(tokens)
      end
    end

    def parse_link_tokens(tokens)
      return if tokens.empty? || tokens.first.first != "quoted"

      href = tokens.first.last
      tooltip, target = link_tail(tokens.drop(1))
      return if href.empty?

      [normalize_href(href), presence(tooltip), presence(target)]
    end

    def link_tail(tokens)
      tooltip = tokens.first.last if tokens.first&.first == "quoted"
      rest = tooltip ? tokens.drop(1) : tokens
      target = rest.first.last if rest.first && rest.first.first == "word"
      [tooltip, target]
    end

    # Mermaid serialises URLs as a browser URL object, which adds the root
    # slash to an origin with no path (`http://example.com` -> `.../`).
    def normalize_href(href)
      match = /\A(https?:\/\/[^\/?#]+)(?=[?#]|\z)/.match(href)
      return href unless match

      "#{match[1]}/#{match.post_match}"
    end

    # Split a Mermaid click/link argument string into quoted and bare tokens.
    def tokens(text)
      text.scan(/"[^"]*"|\S+/).map do |token|
        token.start_with?('"') ? ["quoted", token[1..-2]] : ["word", token]
      end
    end

    def presence(value)
      value unless value.nil? || value.empty?
    end

    private_class_method :parse_link_tokens, :link_tail, :presence
  end
end
