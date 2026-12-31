# frozen_string_literal: true

# rubocop:disable Layout/LineLength, Metrics
require_relative "../../etassia"

module Etassia
  module Notation
    # Graphviz DOT input: parses the common digraph/graph subset and renders
    # it through the deterministic flowchart engine so Ruby and Rust produce
    # identical SVG bytes.
    module Dot
      extend self

      CLAIM = /\A\s*(?:strict\s+)?(?:di)?graph(?:\s+(?:"(?:[^"\\]|\\.)*"|[A-Za-z_][A-Za-z0-9_]*))?\s*\{/
      HEADER = /\A\s*(?:strict\s+)?(di)?graph(?:\s+(?:"(?:[^"\\]|\\.)*"|[A-Za-z_][A-Za-z0-9_]*))?\s*\{/
      BARE_ID = /\A[A-Za-z_][A-Za-z0-9_]*\z/
      WORD_ID = /\A[A-Za-z0-9_.]+\z/
      ARROWS = %w[-> --].freeze
      RANKDIR = /\Arankdir\s*=\s*"?\s*(LR|RL|TB|BT)\s*"?\z/i

      def id
        :dot
      end

      def extensions
        %w[.dot .gv].freeze
      end

      def types
        %i[flowchart].freeze
      end

      def claims?(source)
        source.is_a?(String) && source.b.match?(CLAIM)
      end

      def parse(source)
        unless claims?(source)
          raise Engine::DiagramTypeError,
                "Unable to detect diagram type from source. " \
                "Source must start with a digraph or graph header."
        end
        Mermaid.parse(Translator.new(source).translate)
      end

      # Translates the supported DOT subset into Mermaid flowchart source.
      class Translator
        def initialize(source)
          @source = source.to_s.gsub(/\r\n?/, "\n")
          @nodes = {}
          @order = []
          @edges = []
          @ids = {}
          @used = {}
          @next_id = 0
          @direction = "TD"
          @default_shape = nil
        end

        def translate
          cleaned = strip_comments(@source)
          match = HEADER.match(cleaned)
          fail!("expected a digraph or graph header") unless match
          directed = !match[1].nil?
          open = match.end(0) - 1
          close = cleaned.rindex("}")
          fail!("missing closing brace") unless close && close > open
          fail!("trailing text after graph body") unless cleaned[(close + 1)..].to_s.strip.empty?

          body = cleaned[(open + 1)...close]
            .gsub(/\{\s*rank\s*=\s*same\s*;?([^{}]*)\}/m, '\1')
            .gsub(/\bsubgraph\s+(?:"[^"]*"|[A-Za-z0-9_]+)?\s*\{([^{}]*)\}/m, '\1')
          split_statements(body).each do |stmt|
            parse_statement(stmt, directed)
          end
          render
        end

        private

        def fail!(message)
          raise Etassia::Parser::ParseError, "dot: #{message}"
        end

        def strip_comments(text)
          out = +""
          i = 0
          quote = false
          while i < text.length
            ch = text[i]
            nxt = text[i + 1]
            if quote
              out << ch
              if ch == "\\"
                out << nxt.to_s
                i += 2
                next
              end
              quote = false if ch == '"'
              i += 1
            elsif ch == '"'
              quote = true
              out << ch
              i += 1
            elsif ch == "/" && nxt == "/"
              i += 2
              i += 1 while i < text.length && text[i] != "\n"
            elsif ch == "/" && nxt == "*"
              close = text.index("*/", i + 2)
              fail!("unterminated comment") unless close
              i = close + 2
            else
              out << ch
              i += 1
            end
          end
          fail!("unterminated string") if quote
          out
        end

        def split_statements(body)
          out = []
          buf = +""
          quote = false
          escape = false
          bracket = 0
          body.each_char do |ch|
            if quote
              buf << ch
              if escape then escape = false
              elsif ch == "\\" then escape = true
              elsif ch == '"' then quote = false
              end
            elsif ch == '"'
              quote = true
              buf << ch
            elsif ch == "["
              bracket += 1
              buf << ch
            elsif ch == "]"
              bracket -= 1
              fail!("unmatched ]") if bracket.negative?
              buf << ch
            elsif ch == "{"
              fail!("nested subgraphs are not supported")
            elsif ch == "}"
              fail!("unexpected }")
            elsif [";", "\n"].include?(ch) && bracket.zero?
              out << buf
              buf = +""
            else
              buf << ch
            end
          end
          fail!("unterminated attribute list") unless bracket.zero?
          out << buf
          out.map(&:strip).reject(&:empty?)
        end

        def parse_statement(stmt, _directed)
          main, attrs = split_attrs(stmt)
          fail!("empty statement") if main.empty?
          return parse_default(main, attrs) if %w[node edge
                                                  graph].include?(main.downcase)

          if (dir = RANKDIR.match(main))
            @direction = dir[1].upcase == "TB" ? "TD" : dir[1].upcase
            return
          end
          return if main.match?(/\A[A-Za-z_][A-Za-z0-9_]*\s*=/)

          parts, arrows = split_chain(main)
          fail!("unexpected statement: #{main}") if arrows.empty? && parts.length != 1
          if arrows.empty?
            add_node(parse_node_id(parts.first), attrs)
            return
          end
          parts.each_with_index do |part, index|
            fail!("invalid edge endpoint") if part.empty?
            add_node(parse_node_id(part), {})
            next unless index < arrows.length

            @edges << {
              from: parse_node_id(parts[index]),
              to: parse_node_id(parts[index + 1]),
              directed: arrows[index] == "->",
              label: attrs["label"],
            }
          end
        end

        def parse_default(main, attrs)
          if main.downcase == "node" && attrs["shape"]
            @default_shape = attrs["shape"]
          elsif main.downcase == "graph" && attrs["rankdir"]
            value = attrs["rankdir"].to_s.upcase
            @direction = value == "TB" ? "TD" : value if %w[LR RL TB
                                                            BT].include?(value)
          end
        end

        def split_attrs(stmt)
          open = nil
          quote = false
          i = 0
          while i < stmt.length
            ch = stmt[i]
            if quote
              if ch == "\\" then i += 2
                                 next
              end
              quote = false if ch == '"'
            elsif ch == '"' then quote = true
            elsif ch == "[" && open.nil? then open = i
            end
            i += 1
          end
          return [stmt.strip, {}] unless open

          close = stmt.rindex("]")
          fail!("malformed attribute list") unless close && close > open
          fail!("trailing text after attributes") unless stmt[(close + 1)..].to_s.strip.empty?
          [stmt[0...open].strip, parse_attrs(stmt[(open + 1)...close])]
        end

        def parse_attrs(text)
          attrs = {}
          i = 0
          while i < text.length
            i += 1 while i < text.length && (text[i] =~ /[\s,]/)
            break if i >= text.length

            key_start = i
            i += 1 while i < text.length && text[i] =~ /[A-Za-z0-9_]/
            key = text[key_start...i].downcase
            fail!("invalid attribute") if key.empty?
            i += 1 while i < text.length && text[i] =~ /\s/
            value = nil
            if text[i] == "="
              i += 1
              i += 1 while i < text.length && text[i] =~ /\s/
              if text[i] == '"'
                i += 1
                val = +""
                while i < text.length && text[i] != '"'
                  if text[i] == "\\" && i + 1 < text.length
                    val << text[i + 1]
                    i += 2
                  else
                    val << text[i]
                    i += 1
                  end
                end
                fail!("unterminated attribute string") unless i < text.length
                i += 1
                value = val
              elsif text[i] == "<"
                value, i = read_html_value(text, i)
              else
                start = i
                i += 1 while i < text.length && text[i] !~ /[\s,]/
                value = text[start...i]
              end
            end
            attrs[key] = value
            i += 1 while i < text.length && text[i] !~ /[\s,]/
            i += 1 if i < text.length && text[i] == ","
          end
          attrs
        end

        def read_html_value(text, start)
          depth = 0
          i = start
          raw = +""
          while i < text.length
            raw << text[i]
            depth += 1 if text[i] == "<"
            depth -= 1 if text[i] == ">"
            i += 1
            break if depth.zero?
          end
          fail!("unterminated HTML label") unless depth.zero?
          [strip_html(raw), i]
        end

        def strip_html(raw)
          inner = raw[1...-1].to_s
          inner.gsub(/<[^>]*>/, "")
            .gsub("&lt;", "<").gsub("&gt;", ">")
            .gsub("&amp;", "&").gsub("&quot;", '"').strip
        end

        def split_chain(main)
          parts = []
          arrows = []
          buf = +""
          quote = false
          escape = false
          i = 0
          while i < main.length
            ch = main[i]
            if quote
              buf << ch
              if escape then escape = false
              elsif ch == "\\" then escape = true
              elsif ch == '"' then quote = false
              end
              i += 1
            elsif ch == '"'
              quote = true
              buf << ch
              i += 1
            elsif ARROWS.include?(main[i, 2])
              parts << buf.strip
              arrows << main[i, 2]
              buf = +""
              i += 2
            else
              buf << ch
              i += 1
            end
          end
          fail!("unterminated string") if quote
          parts << buf.strip
          [parts, arrows]
        end

        def parse_node_id(text)
          s = text.strip
          fail!("missing node id") if s.empty?
          if s.start_with?('"')
            match = /\A"((?:[^"\\]|\\.)*)"(?:\s*:\s*[A-Za-z0-9_.-]+)?\z/.match(s)
            fail!("malformed quoted node id") unless match
            return match[1].gsub(/\\(.)/, '\1')
          end
          s = s.split(":", 2).first.to_s
          fail!("invalid node id: #{text}") unless WORD_ID.match?(s)
          s
        end

        def add_node(raw, attrs)
          unless @nodes.key?(raw)
            @nodes[raw] = { label: raw, shape: @default_shape }
            @order << raw
          end
          node = @nodes[raw]
          if attrs.key?("label") && !attrs["label"].nil?
            node[:label] =
              attrs["label"]
          end
          node[:shape] = attrs["shape"] if attrs["shape"]
        end

        def mermaid_id(raw)
          return @ids[raw] if @ids.key?(raw)

          candidate = BARE_ID.match?(raw) && !@used[raw] ? raw : nil
          unless candidate
            loop do
              @next_id += 1
              name = "node#{@next_id}"
              next if @used[name]

              candidate = name
              break
            end
          end
          @ids[raw] = candidate
          @used[candidate] = true
          candidate
        end

        def escape_label(text)
          text.to_s.gsub('"', "&quot;")
        end

        def node_syntax(raw)
          node = @nodes[raw]
          id = mermaid_id(raw)
          label = escape_label(node[:label])
          case node[:shape].to_s.downcase
          when "diamond" then "#{id}{\"#{label}\"}"
          when "circle", "ellipse", "oval" then "#{id}((\"#{label}\"))"
          when "rounded", "stadium", "roundrectangle" then "#{id}(\"#{label}\")"
          else "#{id}[\"#{label}\"]"
          end
        end

        def edge_syntax(edge)
          from = mermaid_id(edge[:from])
          to = mermaid_id(edge[:to])
          op = edge[:directed] ? "-->" : "---"
          label = edge[:label]
          if label && !label.empty?
            "  #{from} #{op}|#{escape_label(label)}| #{to}"
          else
            "  #{from} #{op} #{to}"
          end
        end

        def render
          lines = ["flowchart #{@direction}"]
          @order.each { |raw| lines << "  #{node_syntax(raw)}" }
          @edges.each { |edge| lines << edge_syntax(edge) }
          lines.join("\n")
        end
      end
    end
  end
end

Etassia::Notation.register(Etassia::Notation::Dot)
# rubocop:enable Layout/LineLength, Metrics
