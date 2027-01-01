# frozen_string_literal: true

# rubocop:disable Layout/LineLength, Metrics, Performance/CollectionLiteralInLoop, Lint/HashCompareByIdentity, Lint/DuplicateBranch, Naming/MethodParameterName, Style/OptionalBooleanParameter, Style/StringConcatenation, Style/RedundantInterpolation, Performance/DeletePrefix, Style/SafeNavigation, Style/CaseLikeIf
require_relative "../../etassia"

module Etassia
  module Notation
    # D2 0.12 declarative diagram input. Parses the core shape/container/edge
    # language and renders it through the deterministic flowchart (or sequence)
    # engine so Ruby and Rust produce identical SVG bytes.
    module D2
      extend self

      QUOTED = /"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'/
      KEY = /(?:[A-Za-z_](?:[A-Za-z0-9_.-]*[A-Za-z0-9_.])?|#{QUOTED})/
      LEADING = /\A(?:\s|#[^\n]*\n)*/
      RESERVED_START = /\A(?:direction|shape|vars|classes|layout)\s*:/
      BLOCK_START = /\A#{KEY}\s*:\s*(?:#{QUOTED}|[^\n{}"']*?)?\s*\{/
      ARROW_START = /\A#{KEY}\s*(?:->|<-|<->|-\*|\*-)\s*#{KEY}/
      DASH_START = /\A#{KEY}\s+--\s+#{KEY}\s*(?::[^\n]*)?(?:\n|\z)/

      def id
        :d2
      end

      def extensions
        %w[.d2].freeze
      end

      def types
        %i[flowchart sequence].freeze
      end

      def claims?(source)
        return false unless source.is_a?(String)

        head = source.b.sub(LEADING, "")
        [RESERVED_START, BLOCK_START, ARROW_START, DASH_START]
          .any? { |pattern| pattern.match?(head) }
      rescue StandardError
        false
      end

      def parse(source)
        unless claims?(source)
          raise Engine::DiagramTypeError,
                "Unable to detect diagram type from source. " \
                "Source must start with a D2 declaration."
        end
        translated = Translator.new(source).translate
        Mermaid.parse(translated).with_accessibility_source(translated)
      end

      Token = Struct.new(:type, :value, :line)

      Node = Struct.new(
        :id, :parent, :children, :child_index, :label, :shape, :style,
        :classes, :direction, :layout, :props, keyword_init: true
      ) do
        def container?
          !children.empty?
        end
      end

      Edge = Struct.new(
        :source_ref, :target_ref, :scope, :op, :label, :style,
        :source, :target, keyword_init: true
      )

      # Parses D2 source and translates it into Mermaid source.
      class Translator
        RESERVED_FIRST = %w[
          shape label style class direction near link icon width height layout
          vars classes plugins constraint tooltip source-arrowhead
          target-arrowhead grid-columns grid-rows
        ].freeze

        ARROWS = %w[<-> -> <- -- -* *-].freeze
        DIRECTIONS = {
          "right" => "LR", "left" => "RL", "down" => "TB", "up" => "BT",
          "LR" => "LR", "RL" => "RL", "TB" => "TB", "BT" => "BT"
        }.freeze

        SHAPE_SYNTAX = {
          "rectangle" => :rect,
          "square" => :rect,
          "page" => :rect,
          "document" => :rect,
          "parallelogram" => :parallelogram,
          "cylinder" => :cylinder,
          "stored-data" => :cylinder,
          "queue" => :subroutine,
          "package" => :rounded,
          "step" => :rounded,
          "callout" => :rounded,
          "person" => :stadium,
          "c4-person" => :stadium,
          "diamond" => :diamond,
          "oval" => :stadium,
          "circle" => :circle,
          "hexagon" => :hexagon,
          "cloud" => :stadium,
          "text" => :rect,
          "code" => :rect,
          "class" => :rect,
          "sql-table" => :rect,
          "image" => :rect,
          "port" => :rect,
        }.freeze

        FIELD_SHAPES = %w[sql-table class].freeze

        def initialize(source)
          @source = source.to_s.gsub(/\r\n?/, "\n")
          @tokens = tokenize(@source)
          @pos = 0
          @root = new_node("", nil)
          @classes = {}
          @vars = {}
          @edges = []
          @label_counter = 0
        end

        def translate
          parse_map(@root)
          resolve_edges!
          lines = render
          lines.join("\n") + "\n"
        end

        private

        def fail!(message, token = peek)
          line = token ? token.line : "end"
          raise Etassia::Parser::ParseError, "d2: #{message} (line #{line})"
        end

        def new_node(id, parent)
          Node.new(
            id: id, parent: parent, children: [], child_index: {},
            label: nil, shape: nil, style: {}, classes: [],
            direction: nil, layout: nil, props: {}
          )
        end

        def peek(offset = 0)
          @tokens[@pos + offset]
        end

        def advance
          token = @tokens[@pos]
          @pos += 1 if token
          token
        end

        def skip_seps
          advance while peek && %i[newline semicolon].include?(peek.type)
        end

        # --- tokenizer -----------------------------------------------------

        def tokenize(text)
          tokens = []
          i = 0
          line = 1
          len = text.length
          while i < len
            ch = text[i]
            if ch == "\n"
              tokens << Token.new(:newline, nil, line)
              line += 1
              i += 1
            elsif [" ", "\t", "\f", "\v", "\r"].include?(ch)
              i += 1
            elsif ch == "#"
              i += 1 while i < len && text[i] != "\n"
            elsif ['"', "'"].include?(ch)
              i, line = read_string(text, i, line, tokens, ch)
            elsif ch == "|"
              close = text.index("|", i + 1)
              fail!("unterminated block string", Token.new(:other, nil, line)) unless close
              raw = text[(i + 1)...close]
              line += raw.count("\n")
              raw = raw.sub(/\Amd[ \t]*\n?/, "")
              tokens << Token.new(:string, raw, line)
              i = close + 1
            elsif (arrow = match_arrow(text, i))
              tokens << Token.new(:arrow, arrow, line)
              i += arrow.length
            elsif ["{", "}", ":", ";", "[", "]", "(", ")"].include?(ch)
              type = {
                "{" => :lbrace, "}" => :rbrace, ":" => :colon, ";" => :semicolon,
                "[" => :lbracket, "]" => :rbracket, "(" => :lparen, ")" => :rparen
              }.fetch(ch)
              tokens << Token.new(type, ch, line)
              i += 1
            else
              start = i
              while i < len
                c = text[i]
                break if [" ", "\t", "\n", "\r", "\f", "\v", "#", "{", "}", ":", ";", "[", "]", "(", ")", '"', "'", "|"].include?(c)
                break if match_arrow(text, i)

                i += 1
              end
              word = text[start...i]
              tokens << Token.new(:word, word, line) unless word.empty?
            end
          end
          tokens
        end

        def match_arrow(text, i)
          ARROWS.find { |arrow| text[i, arrow.length] == arrow }
        end

        def read_string(text, i, line, tokens, quote)
          start_line = line
          i += 1
          value = +""
          while i < text.length
            ch = text[i]
            if ch == "\\"
              nxt = text[i + 1]
              value << case nxt
                       when "n" then "\n"
                       when "t" then "\t"
                       when "r" then "\r"
                       when '"', "'", "\\" then nxt
                       else
                         "\\#{nxt}"
                       end
              i += 2
            elsif ch == quote
              i += 1
              tokens << Token.new(:string, value, start_line)
              return [i, line]
            else
              line += 1 if ch == "\n"
              value << ch
              i += 1
            end
          end
          fail!("unterminated string", Token.new(:other, nil, start_line))
        end

        # --- parser --------------------------------------------------------

        def parse_map(node)
          loop do
            skip_seps
            break if peek.nil? || peek.type == :rbrace

            parse_statement(node)
          end
        end

        def parse_statement(node)
          if peek&.type == :lparen
            skip_line
            return
          end
          key = read_key
          fail!("expected a key") unless key
          if glob_key?(key)
            skip_glob_statement
            return
          end

          if peek&.type == :arrow
            parse_connection(node, key)
            return
          end

          if peek&.type == :colon
            advance
            parse_key_value(node, key)
            return
          end

          if peek&.type == :lbrace
            child = resolve_node_path(node, key, create: true)
            parse_node_block(child)
            return
          end

          skip_line
        end

        def glob_key?(key)
          key[:raw].to_s.match?(/[*?&!]/)
        end

        def skip_glob_statement
          depth = 0
          loop do
            token = peek
            break if token.nil?

            if token.type == :lbrace
              depth += 1
              advance
            elsif token.type == :rbrace
              break if depth.zero?

              depth -= 1
              advance
              break if depth.zero?
            elsif depth.zero? && %i[newline semicolon].include?(token.type)
              advance
              break
            else
              advance
            end
          end
        end

        def skip_line
          while peek && !%i[newline semicolon rbrace].include?(peek.type)
            if peek.type == :lbrace
              advance
              skip_balanced_block
              return
            end
            advance
          end
        end

        def skip_balanced_block
          depth = 1
          while depth.positive?
            token = advance
            break if token.nil?

            depth += 1 if token.type == :lbrace
            depth -= 1 if token.type == :rbrace
          end
        end

        def read_key
          token = peek
          return nil unless token && %i[word string].include?(token.type)

          advance
          if token.type == :string
            { segments: [token.value], raw: token.value, quoted: true }
          else
            { segments: token.value.split(".").reject(&:empty?), raw: token.value, quoted: false }
          end
        end

        def reserved_key?(key)
          return false if key[:quoted]
          return true if key[:segments].empty?

          first = key[:segments].first
          RESERVED_FIRST.include?(first) ||
            key[:raw].start_with?("style.", "shape.", "grid-", "source-arrowhead", "target-arrowhead") ||
            key[:raw].match?(/\A(?:width|height)\z/)
        end

        def parse_key_value(node, key)
          if reserved_key?(key)
            apply_property_statement(node, key)
            return
          end

          child = resolve_node_path(node, key, create: true)
          if peek&.type == :lbrace
            parse_node_block(child)
            return
          end

          value = read_value
          child.label = value unless value.nil? || value.empty?
          parse_node_block(child) if peek&.type == :lbrace
          skip_seps if peek&.type == :newline
        end

        def apply_property_statement(node, key)
          raw = key[:raw]
          if node.equal?(@root) && raw.start_with?("vars.")
            prefix = raw.sub("vars.", "")
            if peek&.type == :lbrace
              parse_nested_vars(prefix)
            else
              @vars[prefix] = read_value
              skip_optional_block
            end
            return
          end
          if node.equal?(@root) && raw.start_with?("classes.")
            rest = raw.sub("classes.", "")
            name, prop = rest.split(".", 2)
            if name && prop
              entry = (@classes[name] ||= new_node(name, nil))
              if peek&.type == :lbrace
                if prop == "style"
                  parse_style_block(entry)
                else
                  skip_optional_block
                end
              else
                value = read_value
                skip_optional_block
                apply_property(entry, prop, value) if value
              end
              return
            end
          end
          if raw == "style" && peek&.type == :lbrace
            parse_style_block(node)
            return
          end
          if raw == "vars" && peek&.type == :lbrace
            parse_vars_block(node)
            return
          end
          if raw == "classes" && peek&.type == :lbrace
            parse_classes_block
            return
          end

          value = read_value
          skip_optional_block
          return if value.nil?

          apply_property(node, raw, value)
        end

        def apply_property(node, key, value)
          if node.equal?(@root) && key.start_with?("vars.")
            @vars[key.sub("vars.", "")] = value
            return
          end
          if node.equal?(@root) && key.start_with?("classes.")
            rest = key.sub("classes.", "")
            name, prop = rest.split(".", 2)
            if name && prop
              entry = (@classes[name] ||= new_node(name, nil))
              apply_property(entry, prop, value)
              return
            end
          end

          case key
          when "label"
            node.label = value
          when "shape"
            node.shape = value.to_s
          when "direction"
            node.direction = value.to_s
          when "class"
            node.classes.concat(parse_class_names(value))
          when "layout"
            node.layout = value.to_s
          when /\Astyle\.(.+)\z/
            node.style[Regexp.last_match(1)] = value
          else
            node.props[key] = value
          end
        end

        def parse_class_names(value)
          value.to_s.gsub(/[\[\]]/, " ").split(/[;,\s]+/).reject(&:empty?)
        end

        def parse_style_block(node)
          expect!(:lbrace)
          loop do
            skip_seps
            break if peek.nil? || peek.type == :rbrace

            key = read_key
            break unless key

            expect!(:colon)
            value = read_value
            node.style[key[:raw]] = value if value
            skip_optional_block
          end
          expect!(:rbrace)
        end

        def parse_vars_block(_node)
          expect!(:lbrace)
          loop do
            skip_seps
            break if peek.nil? || peek.type == :rbrace

            key = read_key
            break unless key

            expect!(:colon)
            if peek&.type == :lbrace
              parse_nested_vars(key[:raw])
            else
              @vars[key[:raw]] = read_value
              skip_optional_block
            end
          end
          expect!(:rbrace)
        end

        def parse_nested_vars(prefix)
          expect!(:lbrace)
          loop do
            skip_seps
            break if peek.nil? || peek.type == :rbrace

            key = read_key
            break unless key

            expect!(:colon)
            if peek&.type == :lbrace
              parse_nested_vars("#{prefix}.#{key[:raw]}")
            else
              @vars["#{prefix}.#{key[:raw]}"] = read_value
              skip_optional_block
            end
          end
          expect!(:rbrace)
        end

        def parse_classes_block
          expect!(:lbrace)
          loop do
            skip_seps
            break if peek.nil? || peek.type == :rbrace

            key = read_key
            break unless key

            expect!(:colon)
            entry = (@classes[key[:raw]] ||= new_node(key[:raw], nil))
            if peek&.type == :lbrace
              parse_class_block(entry)
            else
              value = read_value
              apply_property(entry, "label", value) if value
              skip_optional_block
            end
          end
          expect!(:rbrace)
        end

        def parse_class_block(entry)
          expect!(:lbrace)
          loop do
            skip_seps
            break if peek.nil? || peek.type == :rbrace

            key = read_key
            break unless key

            expect!(:colon)
            if key[:raw] == "style" && peek&.type == :lbrace
              parse_style_block(entry)
            else
              value = read_value
              skip_optional_block
              apply_property(entry, key[:raw], value) if value
            end
          end
          expect!(:rbrace)
        end

        def parse_node_block(node)
          expect!(:lbrace)
          parse_map(node)
          expect!(:rbrace)
        end

        def expect!(type)
          token = advance
          fail!("expected #{type}", token) unless token && token.type == type
          token
        end

        def read_value
          token = peek
          return nil if token.nil? || %i[newline semicolon rbrace eof].include?(token.type)

          if token.type == :string
            advance
            return token.value
          end

          parts = []
          depth = 0
          loop do
            t = peek
            break if t.nil?

            if %i[lbracket lparen].include?(t.type)
              depth += 1
              parts << value_text(advance)
            elsif %i[rbracket rparen].include?(t.type)
              depth -= 1
              parts << value_text(advance)
            elsif depth <= 0 && %i[newline semicolon lbrace rbrace].include?(t.type)
              break
            else
              parts << value_text(advance)
            end
          end
          text = parts.join(" ").strip
          text.empty? ? nil : text
        end

        def value_text(token)
          case token.type
          when :string then token.value
          when :lbrace then "{"
          when :rbrace then "}"
          else token.value.to_s
          end
        end

        def skip_optional_block
          return unless peek&.type == :lbrace

          advance
          skip_balanced_block
        end

        def parse_connection(scope, first_key)
          endpoints = [first_key]
          ops = []
          while peek&.type == :arrow
            op = advance.value
            endpoint = read_key
            fail!("expected connection endpoint") unless endpoint
            ops << op
            endpoints << endpoint
          end

          label = nil
          if peek&.type == :colon
            advance
            label = read_value
          end

          edge_style = {}
          if peek&.type == :lbrace
            edge_style = parse_edge_block
          end
          skip_line

          endpoints.each_cons(2).with_index do |(src, dst), index|
            @edges << Edge.new(
              source_ref: src, target_ref: dst, scope: scope,
              op: ops[index], label: label, style: edge_style.dup
            )
          end
        end

        def parse_edge_block
          style = {}
          expect!(:lbrace)
          loop do
            skip_seps
            break if peek.nil? || peek.type == :rbrace

            key = read_key
            break unless key

            expect!(:colon)
            if key[:raw] == "style" && peek&.type == :lbrace
              advance
              parse_style_map_into(style)
            else
              value = read_value
              style[key[:raw]] = value if value && key[:raw].start_with?("style.")
              skip_optional_block
            end
          end
          expect!(:rbrace)
          style.transform_keys { |k| k.sub(/\Astyle\./, "") }
        end

        def parse_style_map_into(style)
          loop do
            skip_seps
            break if peek.nil? || peek.type == :rbrace

            key = read_key
            break unless key

            expect!(:colon)
            value = read_value
            style[key[:raw]] = value if value
            skip_optional_block
          end
          expect!(:rbrace)
        end

        # --- node paths ----------------------------------------------------

        def resolve_node_path(node, key, create:)
          segments = key[:segments]
          return node if segments.empty?

          current = node
          if segments.first == "_"
            current = node.parent || node
            segments = segments[1..]
            return current if segments.empty?
          end
          segments.each do |segment|
            child = current.child_index[segment]
            unless child
              return nil unless create

              child = new_node(segment, current)
              current.children << child
              current.child_index[segment] = child
            end
            current = child
          end
          current
        end

        def resolve_edges!
          @path_index = {}
          index_nodes(@root, [])
          @edges.each do |edge|
            edge.source = resolve_endpoint(edge.scope, edge.source_ref)
            edge.target = resolve_endpoint(edge.scope, edge.target_ref)
          end
          # Resolved nodes may have been created; rebuild the path index.
          @path_index = {}
          index_nodes(@root, [])
        end

        def index_nodes(node, path)
          @path_index[path.join("\x1F")] = node unless node.equal?(@root)
          node.children.each { |child| index_nodes(child, path + [child.id]) }
        end

        def resolve_endpoint(scope, ref)
          segments = ref[:segments]
          base = scope
          if segments.first == "_"
            base = scope.parent || scope
            segments = segments[1..]
            return base if segments.empty?
          end
          current = base
          loop do
            candidate = path_of(current) + segments
            found = @path_index[candidate.join("\x1F")]
            return found if found
            break if current.equal?(@root)

            current = current.parent
          end
          resolve_node_path(base, ref, create: true)
        end

        def path_of(node)
          path = []
          current = node
          while current && !current.equal?(@root)
            path.unshift(current.id)
            current = current.parent
          end
          path
        end

        # --- rendering -----------------------------------------------------

        def render
          root_direction = @root.direction || @root.props["direction"]
          sequence = sequence_diagram?
          return render_sequence if sequence

          lines = ["flowchart #{direction_code(root_direction)}"]
          add_accessibility(lines)
          assign_ids!
          emit_node_children(@root, lines, 1)
          @edges.each do |edge|
            lines << "#{edge_syntax(edge, 1)}"
          end
          emit_styles(@root, lines, 1)
          lines
        end

        def sequence_diagram?
          return true if @root.layout.to_s == "sequence"

          shape = @root.shape.to_s
          %w[sequence sequence-diagram sequence_diagram].include?(shape)
        end

        def render_sequence
          lines = ["sequenceDiagram"]
          add_accessibility(lines)
          lines << "autonumber"
          assign_ids!
          @root.children.each do |child|
            if %w[sequence sequence-diagram sequence_diagram].include?(child.shape.to_s) ||
                %w[sequence sequence-diagram sequence_diagram].include?(child.id)
              next
            end

            label = child.label || child.id
            lines << "participant #{@ids[child.object_id]} as #{sequence_label(label)}"
          end
          @edges.each do |edge|
            src = @ids[edge.source.object_id]
            dst = @ids[edge.target.object_id]
            next unless src && dst

            arrow = sequence_arrow(edge.op)
            label = edge.label.to_s.gsub(/\r\n?|\n/, " ")
            lines << if label.empty?
                       "#{src}#{arrow}#{dst}"
                     else
                       "#{src}#{arrow}#{dst}: #{label}"
                     end
          end
          lines
        end

        def sequence_arrow(op)
          case op
          when "<-" then "->>"
          when "--" then "-->>"
          when "<->" then "<<->>"
          else "->>"
          end
        end

        def sequence_label(label)
          label.to_s.gsub(/\r\n?|\n/, " ").strip
        end

        def add_accessibility(lines)
          title = @vars["d2-config.title"] || @vars["title"]
          desc = @vars["d2-config.description"] || @vars["description"]
          unless title.to_s.empty?
            lines << "accTitle: #{title.to_s.gsub(/\r\n?|\n/, ' ').strip}"
          end
          return if desc.to_s.empty?

          lines << "accDescr: #{desc.to_s.gsub(/\r\n?|\n/, ' ').strip}"
        end

        def direction_code(dir)
          DIRECTIONS.fetch(dir.to_s, "TB")
        end

        def assign_ids!
          @ids = {}
          @used_ids = {}
          @root.children.each { |child| assign_node_id(child) }
        end

        def assign_node_id(node)
          path = path_of(node)
          raw = path.map { |seg| seg.to_s.gsub(/[^A-Za-z0-9_]/, "_") }.reject(&:empty?).join("_")
          raw = "n_#{raw}" if raw.empty? || raw.match?(/\A[0-9]/)
          candidate = raw
          n = 2
          while @used_ids[candidate]
            candidate = "#{raw}_#{n}"
            n += 1
          end
          @used_ids[candidate] = true
          @ids[node.object_id] = candidate
          node.children.each { |child| assign_node_id(child) }
        end

        def emit_node_children(node, lines, depth)
          indent = "  " * depth
          node.children.each do |child|
            if child.container? && !field_shape?(child)
              emit_container(child, lines, depth, indent)
            else
              lines << "#{indent}#{leaf_syntax(child)}"
            end
          end
        end

        def emit_container(node, lines, depth, indent)
          label = node.label || node.id
          lines << "#{indent}subgraph #{@ids[node.object_id]}[#{escape_label(label)}]"
          inner = "  " * (depth + 1)
          if node.direction
            lines << "#{inner}direction #{direction_code(node.direction)}"
          end
          emit_node_children(node, lines, depth + 1)
          lines << "#{indent}end"
        end

        def field_shape?(node)
          FIELD_SHAPES.include?(resolved_shape(node))
        end

        def resolved_shape(node)
          shape = node.shape
          if shape.nil? || shape.empty?
            node.classes.each do |name|
              entry = @classes[name]
              shape = entry.shape if entry && entry.shape && !entry.shape.empty?
              break if shape
            end
          end
          shape = "rectangle" if shape.nil? || shape.empty?
          shape = shape.to_s
          shape = "sql-table" if shape == "sql_table"
          shape = "c4-person" if shape == "person" && false
          shape == "sequence_diagram" ? "sequence-diagram" : shape
        end

        def resolved_style(node)
          style = {}
          node.classes.each do |name|
            entry = @classes[name]
            style.merge!(entry.style) if entry
          end
          style.merge!(node.style)
          style
        end

        def resolved_label(node)
          label = node.label
          if label.nil? || label.empty?
            node.classes.each do |name|
              entry = @classes[name]
              label = entry.label if entry && entry.label && !entry.label.empty?
              break if label && !label.empty?
            end
          end
          label = node.id if label.nil? || label.empty?
          label = label.to_s
          if field_shape?(node)
            extra = node.children.map do |child|
              col = child.label || child.id
              "#{child.id} #{col}"
            end
            label = ([label] + extra).reject(&:empty?).join("\n") unless extra.empty?
          end
          label
        end

        def leaf_syntax(node)
          id = @ids[node.object_id]
          label = escape_label(resolved_label(node))
          shape = resolved_shape(node)
          type = SHAPE_SYNTAX.fetch(shape, :rect)
          case type
          when :rounded then "#{id}(\"#{label}\")"
          when :circle then "#{id}((\"#{label}\"))"
          when :diamond then "#{id}{\"#{label}\"}"
          when :cylinder then "#{id}[(\"#{label}\")]"
          when :stadium then "#{id}([\"#{label}\"])"
          when :hexagon then "#{id}{{\"#{label}\"}}"
          when :parallelogram then "#{id}[/\"#{label}\"/]"
          when :subroutine then "#{id}[[\"#{label}\"]]"
          else "#{id}[\"#{label}\"]"
          end
        end

        def edge_syntax(edge, depth)
          indent = "  " * depth
          src = @ids[edge.source.object_id]
          dst = @ids[edge.target.object_id]
          op = edge[:op] || "->"
          # determine Mermaid operator
          arrow_src = if op.start_with?("<")
                        "<"
                      else
                        (op.start_with?("*") ? "*" : "")
                      end
          arrow_dst = if op.end_with?(">")
                        ">"
                      else
                        (op.end_with?("*") ? "*" : "")
                      end
          if arrow_src == "<" && arrow_dst.empty?
            src, dst = dst, src
            arrow_src = ""
            arrow_dst = ">"
          end
          mermaid_op = if arrow_src == "<" && arrow_dst == ">"
                         "<-->"
                       elsif arrow_dst == ">"
                         "-->"
                       elsif op == "--"
                         "---"
                       else
                         "-->"
                       end
          label = edge.label.to_s
          if label.empty?
            "#{indent}#{src} #{mermaid_op} #{dst}"
          else
            "#{indent}#{src} #{mermaid_op}|#{escape_label(label)}| #{dst}"
          end
        end

        def emit_styles(node, lines, depth)
          return if field_shape?(node)

          indent = "  " * depth
          node.children.each do |child|
            style = resolved_style(child)
            decls = []
            fill = style["fill"]
            stroke = style["stroke"]
            decls << "fill:#{paint_value(fill)}" if valid_paint?(fill)
            decls << "stroke:#{paint_value(stroke)}" if valid_paint?(stroke)
            if resolved_shape(child) == "text"
              decls << "fill:none" unless valid_paint?(fill)
              decls << "stroke:none" unless valid_paint?(stroke)
            end
            lines << "#{indent}style #{@ids[child.object_id]} #{decls.join(',')}" unless decls.empty?
            emit_styles(child, lines, depth + 1)
          end
        end

        def valid_paint?(value)
          return false if value.nil?

          v = paint_value(value)
          return false if v.empty?
          return false if v.match?(/[\s,;'"<>{}|]/)

          v.match?(/\A#[0-9A-Fa-f]{3,8}\z/) || v.match?(/\A(?:rgb|rgba|hsl|hsla)\([^)]*\)\z/) || v.match?(/\A[a-zA-Z][a-zA-Z0-9-]*\z/)
        end

        def paint_value(value)
          value.to_s.strip
        end

        def escape_label(text)
          text.to_s
            .gsub(/\r\n?|\n/, "<br/>")
            .gsub('"', "&quot;")
        end
      end
    end
  end
end
# rubocop:enable Layout/LineLength, Metrics, Performance/CollectionLiteralInLoop, Lint/HashCompareByIdentity, Lint/DuplicateBranch, Naming/MethodParameterName, Style/OptionalBooleanParameter, Style/StringConcatenation, Style/RedundantInterpolation, Performance/DeletePrefix, Style/SafeNavigation, Style/CaseLikeIf

Etassia::Notation.register(Etassia::Notation::D2)
