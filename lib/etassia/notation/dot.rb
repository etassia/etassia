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
      ASSIGNMENT = /\A([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.+)\z/m
      SUBGRAPH_HEADER = /\Asubgraph(?:\s+("(?:[^"\\]|\\.)*"|[A-Za-z0-9_]+))?\s*\z/i
      CELL_TAGS = %w[td th].freeze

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

      # A DOT block or the graph body: direct nodes, nested clusters and
      # edges in declaration order, with block-level attributes (label,
      # rank=same) captured from assignments inside the block.
      class Container
        attr_reader :items
        attr_accessor :label, :rank_same

        def initialize
          @items = []
          @label = nil
          @rank_same = false
        end
      end

      # Translates the supported DOT subset into Mermaid flowchart source.
      class Translator
        def initialize(source)
          @source = source.to_s.gsub(/\r\n?/, "\n")
          @nodes = {}
          @ids = {}
          @sub_ids = {}
          @used = {}
          @next_id = 0
          @next_sub_id = 0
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
          @root, = parse_body(body, 0, directed, nested: false)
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

        def parse_body(text, start, directed, nested:)
          container = Container.new
          buf = +""
          quote = false
          escape = false
          bracket = 0
          i = start
          while i < text.length
            ch = text[i]
            if quote
              buf << ch
              if escape then escape = false
              elsif ch == "\\" then escape = true
              elsif ch == '"' then quote = false
              end
              i += 1
              next
            end
            case ch
            when '"'
              quote = true
              buf << ch
              i += 1
            when "["
              bracket += 1
              buf << ch
              i += 1
            when "]"
              bracket -= 1
              fail!("unmatched ]") if bracket.negative?
              buf << ch
              i += 1
            when "{"
              fail!("unexpected {") unless bracket.zero?
              header = buf.strip
              buf = +""
              child, i = parse_body(text, i + 1, directed, nested: true)
              attach_block(container, header, child)
            when "}"
              fail!("unexpected }") unless bracket.zero?
              fail!("unexpected }") unless nested
              flush_statement(buf, container, directed)
              return [container, i + 1]
            when ";", "\n"
              if bracket.zero?
                flush_statement(buf, container, directed)
                buf = +""
              else
                buf << ch
              end
              i += 1
            else
              buf << ch
              i += 1
            end
          end
          fail!("unterminated string") if quote
          fail!("unterminated attribute list") unless bracket.zero?
          fail!("missing closing brace") if nested
          flush_statement(buf, container, directed)
          [container, i]
        end

        def attach_block(container, header, child)
          header = header.strip
          if header.empty?
            container.items.concat(child.items)
            return
          end
          match = SUBGRAPH_HEADER.match(header)
          fail!("unexpected block header: #{header}") unless match
          raw = match[1] ? unquote_value(match[1]) : nil
          cluster = raw.to_s.downcase.start_with?("cluster") || !child.label.nil?
          if cluster
            container.items << [:subgraph, {
              raw: raw,
              label: child.label || raw,
              children: child.items,
            }]
          else
            container.items.concat(child.items)
          end
        end

        def flush_statement(buf, container, directed)
          stmt = buf.strip
          return if stmt.empty?

          parse_statement(stmt, container, directed)
        end

        def parse_statement(stmt, container, _directed)
          main, attrs = split_attrs(stmt)
          fail!("empty statement") if main.empty?
          if %w[node edge graph].include?(main.downcase)
            parse_default(main.downcase, attrs, container)
            return
          end
          if (assignment = ASSIGNMENT.match(main))
            handle_assignment(assignment, container)
            return
          end

          parts, arrows = split_chain(main)
          fail!("unexpected statement: #{main}") if arrows.empty? && parts.length != 1
          if arrows.empty?
            add_node(parse_node_id(parts.first), attrs, container)
            return
          end
          label = combined_edge_label(attrs)
          parts.each_with_index do |part, index|
            fail!("invalid edge endpoint") if part.empty?
            add_node(parse_node_id(part), {}, container)
            next unless index < arrows.length

            container.items << [:edge, {
              from: parse_node_id(parts[index]),
              to: parse_node_id(parts[index + 1]),
              directed: arrows[index] == "->",
              label: label,
            }]
          end
        end

        def handle_assignment(assignment, container)
          key = assignment[1].downcase
          value = unquote_value(assignment[2])
          case key
          when "rankdir"
            set_direction(value)
          when "rank"
            container.rank_same = true if value.downcase == "same"
          when "label"
            container.label = value
          end
        end

        def parse_default(main, attrs, container)
          if main == "node"
            @default_shape = attrs["shape"] if attrs["shape"]
          elsif main == "graph"
            set_direction(attrs["rankdir"]) if attrs["rankdir"]
            container.label = attrs["label"] if attrs["label"]
            container.rank_same = true if attrs["rank"].to_s.downcase == "same"
          end
        end

        def set_direction(value)
          direction = value.to_s.upcase
          return unless %w[LR RL TB BT].include?(direction)

          @direction = direction == "TB" ? "TD" : direction
        end

        def combined_edge_label(attrs)
          parts = %w[taillabel label headlabel].filter_map do |key|
            value = attrs[key].to_s.strip
            value unless value.empty?
          end
          parts.empty? ? nil : parts.join("<br/>")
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
          [html_to_mermaid(raw), i]
        end

        # DOT HTML-like labels become Mermaid multi-line labels. Tables keep
        # one output line per row; each cell's nested table contributes its
        # rows; named and numeric entities are decoded once.
        def html_to_mermaid(raw)
          inner = raw.to_s
          inner = inner[1...-1] if inner.start_with?("<") && inner.end_with?(">")
          tokens = tokenize_html(inner)
          lines = if inner.match?(/<table(?:\s|>)/i)
                    table_html_lines(tokens)
                  else
                    inline_html_lines(tokens)
                  end
          lines.map { |line| collapse_html_line(line) }.reject(&:empty?).join("<br/>")
        end

        def tokenize_html(text)
          tokens = []
          text.scan(/<[^>]*>|[^<]+/m) do |part|
            if part.start_with?("<")
              body = part[1...-1].to_s.strip
              closing = body.start_with?("/")
              body = body[1..].to_s if closing
              name = body.split(/[\s\/>]/, 2).first.to_s.downcase
              tokens << [:tag, name, closing]
            else
              tokens << [:text, part]
            end
          end
          tokens
        end

        def inline_html_lines(tokens)
          text = +""
          tokens.each do |kind, value, _closing|
            if kind == :text
              text << decode_html_entities(value)
            elsif value == "br"
              text << "\n"
            end
          end
          split_html_lines(text)
        end

        def table_html_lines(tokens)
          lines = []
          i = 0
          while i < tokens.length
            kind, value, closing = tokens[i]
            if kind == :tag && value == "table" && !closing
              parsed, i = parse_html_table(tokens, i + 1)
              lines.concat(parsed)
            else
              i += 1
            end
          end
          lines
        end

        def parse_html_table(tokens, index)
          lines = []
          row = []
          while index < tokens.length
            kind, value, closing = tokens[index]
            if kind == :tag && value == "table" && closing
              flush_html_row(lines, row)
              return [lines, index + 1]
            elsif kind == :tag && value == "tr" && closing
              flush_html_row(lines, row)
              row = []
              index += 1
            elsif kind == :tag && CELL_TAGS.include?(value) && !closing
              cell, index = parse_html_cell(tokens, index + 1)
              row << cell
            elsif kind == :tag && value == "table" && !closing
              nested, index = parse_html_table(tokens, index + 1)
              lines.concat(nested)
            else
              index += 1
            end
          end
          flush_html_row(lines, row)
          [lines, index]
        end

        def parse_html_cell(tokens, index)
          lines = []
          plain = +""
          depth = 0
          while index < tokens.length
            kind, value, closing = tokens[index]
            if kind == :tag && CELL_TAGS.include?(value)
              if closing
                if depth.zero?
                  lines.concat(split_html_lines(decode_html_entities(plain)))
                  return [lines, index + 1]
                end
                depth -= 1
              else
                depth += 1
              end
              index += 1
            elsif kind == :tag && value == "table"
              if closing
                index += 1
              else
                lines.concat(split_html_lines(decode_html_entities(plain)))
                plain = +""
                nested, index = parse_html_table(tokens, index + 1)
                lines.concat(nested)
              end
            elsif kind == :tag && value == "br"
              plain << "\n"
              index += 1
            elsif kind == :text
              plain << decode_html_entities(value)
              index += 1
            else
              index += 1
            end
          end
          lines.concat(split_html_lines(decode_html_entities(plain)))
          [lines, index]
        end

        def flush_html_row(lines, row)
          return if row.empty?

          if row.all? { |cell| cell.length <= 1 }
            text = row.filter_map { |cell| cell.first.to_s.strip }
              .reject(&:empty?).join(" ")
            lines << text unless text.empty?
          else
            row.each { |cell| lines.concat(cell) }
          end
        end

        def split_html_lines(text)
          text.to_s.split("\n", -1).map { |line| collapse_html_line(line) }
            .reject(&:empty?)
        end

        def collapse_html_line(line)
          line.gsub(/[ \t\r\f]+/, " ").strip
        end

        def decode_html_entities(text)
          text.to_s.gsub(/&(#x[0-9A-Fa-f]+|#[0-9]+|[A-Za-z][A-Za-z0-9]+);/) do |match|
            entity = Regexp.last_match(1)
            case entity
            when /\A#x/i then safe_codepoint(entity[2..].to_i(16), match)
            when /\A#/ then safe_codepoint(entity[1..].to_i, match)
            when "lt" then "<"
            when "gt" then ">"
            when "amp" then "&"
            when "quot" then '"'
            when "apos" then "'"
            when "nbsp" then " "
            else match
            end
          end
        end

        def safe_codepoint(code, fallback)
          return fallback if code.zero? || code > 0x10FFFF ||
            (0xD800..0xDFFF).cover?(code)

          [code].pack("U")
        rescue RangeError
          fallback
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

        def unquote_value(text)
          s = text.to_s.strip
          return s unless s.length >= 2 && s.start_with?('"') && s.end_with?('"')

          s[1...-1].gsub(/\\(.)/, '\1')
        end

        def add_node(raw, attrs, container)
          unless @nodes.key?(raw)
            @nodes[raw] = { label: raw, shape: @default_shape }
            container.items << [:node, raw]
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

        def subgraph_mermaid_id(raw)
          key = raw || "subgraph"
          return @sub_ids[key] if @sub_ids.key?(key)

          candidate = raw && BARE_ID.match?(raw) && !@used[raw] ? raw : nil
          unless candidate
            loop do
              @next_sub_id += 1
              name = "subgraph#{@next_sub_id}"
              next if @used[name]

              candidate = name
              break
            end
          end
          @sub_ids[key] = candidate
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

        def edge_syntax(edge, indent)
          from = mermaid_id(edge[:from])
          to = mermaid_id(edge[:to])
          op = edge[:directed] ? "-->" : "---"
          label = edge[:label]
          if label && !label.empty?
            "#{indent}#{from} #{op}|#{escape_label(label)}| #{to}"
          else
            "#{indent}#{from} #{op} #{to}"
          end
        end

        def render
          lines = ["flowchart #{@direction}"]
          render_items(@root.items, lines, 0)
          lines.join("\n")
        end

        def render_items(items, lines, depth)
          indent = "  " * (depth + 1)
          nodes = []
          subgraphs = []
          edges = []
          items.each do |kind, value|
            case kind
            when :node then nodes << value
            when :subgraph then subgraphs << value
            when :edge then edges << value
            end
          end
          nodes.each { |raw| lines << "#{indent}#{node_syntax(raw)}" }
          subgraphs.each do |subgraph|
            id = subgraph_mermaid_id(subgraph[:raw])
            title = subgraph[:label].to_s.empty? ? id : subgraph[:label]
            lines << "#{indent}subgraph #{id}[#{escape_label(title)}]"
            render_items(subgraph[:children], lines, depth + 1)
            lines << "#{indent}end"
          end
          edges.each { |edge| lines << edge_syntax(edge, indent) }
        end
      end
    end
  end
end

Etassia::Notation.register(Etassia::Notation::Dot)
# rubocop:enable Layout/LineLength, Metrics
