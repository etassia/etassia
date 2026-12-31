# frozen_string_literal: true

require_relative "source"

module Etassia
  # Reads the accessibility statements Mermaid diagrams carry outside their
  # geometry (`accTitle`, `accDescr`) so the SVG document can expose the same
  # accessible name and description Mermaid.js does.
  #
  # Scanning is notation-level rather than per grammar: every Mermaid diagram
  # type carries these statements with the same keyword and delimiter shapes.
  # Values follow Mermaid's common database normalisation: the title is
  # trimmed, and a description has leading indentation after a newline
  # removed, which is what mmdc writes into its `<title>` and `<desc>`
  # elements. Later statements replace earlier ones; an empty value clears
  # the earlier text, as Mermaid's `setAccTitle`/`setAccDescription` do.
  module Accessibility
    KEYWORD = /\bacc(?:Title|Descr)\b/i
    DELIMITER = /\A[ \t]*([:{])[ \t]*/
    private_constant :KEYWORD, :DELIMITER

    module_function

    # @param source [String] diagram source
    # @return [Array(String, String)] [title, description], nil where absent
    def extract(source)
      body = Source.split(source)[:body].to_s
      state = { title: nil, description: nil }
      position = 0
      while (match = KEYWORD.match(body, position))
        position = read_statement(body, match, state)
      end
      [presence(state[:title]), presence(state[:description])]
    end

    def read_statement(body, match, state)
      start = match.begin(0)
      finish = match.end(0)
      prefix = body[line_start(body, start)...start]
      return finish if comment_prefix?(prefix) || prefix.count('"').odd?

      delimiter = DELIMITER.match(body[finish..])
      return finish unless delimiter

      read_value(body, match, finish, delimiter, state)
    end

    def read_value(body, match, finish, delimiter, state)
      name = match[0].casecmp?("accTitle") ? :title : :description
      symbol = delimiter[1]
      value_start = finish + delimiter.end(0)
      return finish if symbol == "{" && name != :description

      if symbol == "{"
        read_description_block(body, value_start, state)
      else
        read_single_line(body, value_start, name, state)
      end
    end

    def read_single_line(body, value_start, name, state)
      newline = body.index("\n", value_start) || body.length
      raw = body[value_start...newline]
      state[name] = if name == :title
                      normalize_title(raw)
                    else
                      normalize_description(raw)
                    end
      newline
    end

    def read_description_block(body, value_start, state)
      close = body.index("}", value_start)
      raw = close ? body[value_start...close] : body[value_start..]
      state[:description] = normalize_description(raw)
      close ? close + 1 : body.length
    end

    def line_start(text, index)
      newline = text.rindex("\n", index - 1)
      newline ? newline + 1 : 0
    end

    def comment_prefix?(prefix)
      prefix.include?("%%")
    end

    def normalize_title(raw)
      raw.strip
    end

    def normalize_description(raw)
      raw.strip.gsub(/\n\s+/, "\n")
    end

    def presence(value)
      value unless value.nil? || value.empty?
    end

    private_class_method :read_statement, :read_value, :read_single_line,
                         :read_description_block, :line_start,
                         :comment_prefix?, :normalize_title,
                         :normalize_description, :presence
  end
end
