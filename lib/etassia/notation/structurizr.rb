# frozen_string_literal: true

# rubocop:disable Layout/LineLength, Metrics, Performance/CollectionLiteralInLoop, Lint/HashCompareByIdentity, Lint/DuplicateBranch, Naming/MethodParameterName, Style/OptionalBooleanParameter, Style/StringConcatenation, Style/RedundantInterpolation, Performance/DeletePrefix, Style/SafeNavigation, Style/CaseLikeIf
require_relative "../../etassia"

module Etassia
  module Notation
    # Structurizr C4 model DSL input. Parses the workspace/model/views subset
    # and renders each selected view through the deterministic C4 engine so
    # Ruby and Rust produce identical SVG bytes.
    module Structurizr
      extend self

      CLAIM = /\A(?:(?:\s+)|(?:(?:\/\/|#)[^\n]*\n)|(?:\/\*(?:[^*]|\*(?!\/))*\*\/)|(?:![^\n]*\n))*(?:\xEF\xBB\xBF)?workspace(?:\s|\{|")/

      def id
        :structurizr
      end

      def extensions
        %w[.dsl].freeze
      end

      def types
        %i[c4].freeze
      end

      def claims?(source)
        return false unless source.is_a?(String)

        source.b.match?(CLAIM)
      rescue StandardError
        false
      end

      def parse(source)
        unless claims?(source)
          raise Engine::DiagramTypeError,
                "Unable to detect diagram type from source. " \
                "Source must start with a workspace block."
        end
        Mermaid.parse(Translator.new(source).translate)
      end

      Token = Struct.new(:type, :value, :line)

      Element = Struct.new(
        :key, :local_id, :kind, :name, :description, :technology, :tags,
        :parent_key, :link, keyword_init: true
      )

      Relationship = Struct.new(
        :key, :source, :target, :description, :technology, :tags,
        keyword_init: true
      )

      ViewSpec = Struct.new(
        :kind, :scope, :key, :description, :includes, :excludes,
        :dynamic, :auto_layout, keyword_init: true
      )

      # Tokenizes and parses a Structurizr DSL document, then translates the
      # first renderable view into Mermaid C4 source.
      class Translator
        ELEMENT_KEYWORDS = {
          "person" => :person,
          "softwaresystem" => :software_system,
          "container" => :container,
          "component" => :component,
          "element" => :custom,
          "group" => :group,
          "enterprise" => :enterprise,
          "deploymentenvironment" => :deployment_environment,
          "deploymentnode" => :deployment_node,
          "infrastructurenode" => :infrastructure_node,
          "softwaresysteminstance" => :software_system_instance,
          "containerinstance" => :container_instance,
          "deploymentgroup" => :deployment_group,
        }.freeze

        VIEW_KINDS = {
          "systemlandscape" => :system_landscape,
          "systemcontext" => :system_context,
          "container" => :container,
          "component" => :component,
          "dynamic" => :dynamic,
          "deployment" => :deployment,
          "filtered" => :filtered,
          "image" => :image,
          "custom" => :custom,
        }.freeze

        VIEW_HEADERS = {
          system_landscape: "C4Context",
          system_context: "C4Context",
          container: "C4Container",
          component: "C4Component",
          dynamic: "C4Dynamic",
          deployment: "C4Deployment",
        }.freeze

        PROPERTY_SETTERS = %w[
          name description technology tag tags url instances healthcheck
          properties perspectives
        ].freeze

        def initialize(source)
          @source = source.to_s.gsub(/\r\n?/, "\n")
          @tokens = tokenize(@source)
          @pos = 0
          @elements = {}
          @relationships = []
          @views = []
          @variables = {}
          @hierarchical = false
          @scope_stack = []
          @view = nil
          @dynamic_relationships = []
        end

        def translate
          parse_document
          view = renderable_view
          render_view(view)
        end

        private

        def fail!(message, token = peek)
          line = token ? token.line : "end"
          raise Etassia::Parser::ParseError, "structurizr: #{message} (line #{line})"
        end

        def peek(offset = 0)
          @tokens[@pos + offset]
        end

        def advance
          token = @tokens[@pos]
          @pos += 1 if token
          token
        end

        def skip_newlines
          advance while peek && peek.type == :newline
        end

        def token_is?(type, value = nil)
          token = peek
          return false unless token && token.type == type
          return true if value.nil?

          token.value == value
        end

        def take_word
          token = advance
          fail!("expected a word", token) unless token && token.type == :word
          token.value
        end

        def expect!(type, value = nil)
          token = advance
          return token if token && token.type == type && (value.nil? || token.value == value)

          fail!("expected #{value || type}", token)
        end

        # --- tokenizer -----------------------------------------------------

        def tokenize(text)
          tokens = []
          i = 0
          line = 1
          line_start = true
          len = text.length
          while i < len
            ch = text[i]
            if ch == "\n"
              tokens << Token.new(:newline, nil, line)
              line += 1
              i += 1
              line_start = true
            elsif [" ", "\t", "\f", "\v"].include?(ch)
              i += 1
            elsif line_start && (ch == "#" || (ch == "/" && text[i + 1] == "/"))
              i += 1 while i < len && text[i] != "\n"
            elsif ch == "/" && text[i + 1] == "*"
              close = text.index("*/", i + 2)
              fail!("unterminated block comment", Token.new(:other, nil, line)) unless close
              line += text[i...close].count("\n")
              i = close + 2
            elsif ch == "/" && text[i + 1] == "/"
              i += 1 while i < len && text[i] != "\n"
            elsif ch == '"'
              i, line, tokens = read_string(text, i, line, tokens)
              line_start = false
            elsif ["{", "}", "="].include?(ch)
              type = { "{" => :lbrace, "}" => :rbrace, "=" => :equals }.fetch(ch)
              tokens << Token.new(type, ch, line)
              i += 1
              line_start = false
            elsif ch == "-" && text[i + 1] == ">"
              tokens << Token.new(:arrow, "->", line)
              i += 2
              line_start = false
            elsif ch == "-" && text[i + 1] == "/" && text[i + 2] == ">"
              tokens << Token.new(:no_arrow, "-/>", line)
              i += 3
              line_start = false
            elsif ["(", ")", ",", ";"].include?(ch)
              i += 1
            else
              start = i
              line_start = false
              while i < len
                c = text[i]
                break if [" ", "\t", "\n", "\r", "\f", "\v", "{", "}", "=", '"'].include?(c)
                break if c == "-" && [">", "/"].include?(text[i + 1])
                break if c == "/" && ["/", "*"].include?(text[i + 1])

                i += 1
              end
              word = text[start...i]
              tokens << Token.new(:word, word, line) unless word.empty?
            end
          end
          tokens
        end

        def read_string(text, i, line, tokens)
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
                       when '"', "\\" then nxt
                       else
                         "\\#{nxt}"
                       end
              i += 2
            elsif ch == '"'
              i += 1
              tokens << Token.new(:string, value, start_line)
              return [i, line, tokens]
            else
              line += 1 if ch == "\n"
              value << ch
              i += 1
            end
          end
          fail!("unterminated string", Token.new(:other, nil, start_line))
        end

        # --- document ------------------------------------------------------

        def parse_document
          skip_newlines
          handle_leading_directives
          skip_newlines
          fail!("expected a workspace block") unless token_is?(:word, "workspace")

          advance
          header = take_header_tokens
          fail!("expected { after workspace header") unless token_is?(:lbrace)
          advance
          @workspace_name = string_or_word(header[0]) if header[0]
          @workspace_description = string_or_word(header[1]) if header[1]
          parse_workspace_body
          expect!(:rbrace)
          skip_newlines
          fail!("trailing text after workspace") if peek
        end

        def handle_leading_directives
          while peek && peek.type == :word && peek.value.start_with?("!")
            directive = advance.value
            handle_directive(directive, consume_to_line: true)
            skip_newlines
          end
        end

        def take_header_tokens
          out = []
          out << advance while peek && !%i[newline lbrace rbrace eof].include?(peek.type)
          out
        end

        def string_or_word(token)
          return "" unless token

          token.value.to_s
        end

        def parse_workspace_body
          loop do
            skip_newlines
            break if peek.nil? || token_is?(:rbrace)

            if peek.type == :word
              word = peek.value.downcase
              if word == "model"
                advance
                parse_block { parse_model_body }
              elsif word == "views"
                advance
                parse_block { parse_views_body }
              elsif %w[styles configuration documentation decisions properties themes theme].include?(word)
                advance
                skip_statement
              elsif word.start_with?("!")
                advance
                handle_directive(word, consume_to_line: true)
              else
                skip_statement
              end
            else
              skip_statement
            end
          end
        end

        # --- model ---------------------------------------------------------

        def parse_model_body
          loop do
            skip_newlines
            break if peek.nil? || token_is?(:rbrace)

            parse_model_statement
          end
        end

        def parse_model_statement
          if peek&.type == :word && peek.value.start_with?("!")
            directive = advance.value
            handle_directive(directive, consume_to_line: true)
            return
          end

          if peek&.type == :arrow
            advance
            parse_relationship(nil, nil)
            return
          end

          first = peek
          if first && first.type == :word && peek(1)&.type == :equals
            local_id = advance.value
            advance
            keyword = peek
            kind = keyword && keyword.type == :word ? ELEMENT_KEYWORDS[keyword.value.downcase] : nil
            if kind
              advance
              parse_element_declaration(kind, local_id)
            else
              parse_relationship_expression(local_id)
            end
            return
          end

          kind = first && first.type == :word ? ELEMENT_KEYWORDS[first.value.downcase] : nil
          if kind
            advance
            if kind == :group
              header = take_header_tokens
              if token_is?(:lbrace)
                element = build_group(nil, header)
                register_element(element)
                skip_optional_block do
                  push_scope(element.key)
                  begin
                    parse_element_body(element)
                  ensure
                    pop_scope
                  end
                end
              else
                apply_group_property(header)
                skip_optional_block
              end
              return
            end
            parse_element_declaration(kind, nil)
            return
          end

          if inside_element? && first && first.type == :word && PROPERTY_SETTERS.include?(first.value.downcase)
            setter = advance.value.downcase
            args = take_header_tokens
            apply_property_setter(setter, args) unless @scope_stack.empty?
            skip_optional_block
            return
          end

          if first && first.type == :word && peek(1)&.type == :arrow
            source_ref = advance.value
            advance
            parse_relationship(source_ref, nil)
            return
          end

          skip_statement
        end

        def parse_element_declaration(kind, local_id)
          header = take_header_tokens
          element = if kind == :group
                      build_group(local_id, header)
                    else
                      build_element(kind, local_id, header)
                    end
          register_element(element)
          skip_optional_block do
            push_scope(element.key)
            begin
              parse_element_body(element)
            ensure
              pop_scope
            end
          end
        end

        def parse_element_body(_element)
          loop do
            skip_newlines
            break if peek.nil? || token_is?(:rbrace)

            parse_model_statement
          end
        end

        def build_group(local_id, header)
          name = string_or_word(header[0])
          id = local_id || auto_id(name, "group")
          Element.new(
            key: key_for(id), local_id: id, kind: :group, name: name,
            description: "", technology: "", tags: [], parent_key: current_parent_key
          )
        end

        def build_element(kind, local_id, header)
          args = header.dup
          if %i[software_system_instance container_instance].include?(kind)
            ref = string_or_word(args.shift)
            target = resolve_element(ref)
            name = target ? target.name : ref
            id = local_id || auto_id(name, kind.to_s)
            tags = args.map { |t| string_or_word(t) }.flat_map { |t| split_tags(t) }
            return Element.new(
              key: key_for(id), local_id: id, kind: kind, name: name,
              description: "", technology: "", tags: tags,
              parent_key: current_parent_key, link: nil
            )
          end

          strings = args.map { |t| string_or_word(t) }
          name = strings[0].to_s
          description = strings[1].to_s
          technology = ""
          tags = []
          case kind
          when :person, :software_system, :custom
            tags = strings[2..] || []
          when :container, :component, :deployment_node, :infrastructure_node
            technology = strings[2].to_s
            tags = strings[3..] || []
          when :enterprise, :deployment_environment, :deployment_group
            tags = strings[1..] || []
          end
          id = local_id || auto_id(name, kind.to_s)
          Element.new(
            key: key_for(id), local_id: id, kind: kind, name: name,
            description: description, technology: technology,
            tags: tags.flat_map { |t| split_tags(t) },
            parent_key: current_parent_key, link: nil
          )
        end

        def split_tags(value)
          value.to_s.split(",").map(&:strip).reject(&:empty?)
        end

        def register_element(element)
          @elements[element.key] = element
          element
        end

        def auto_id(name, fallback)
          slug = name.downcase.gsub(/[^a-z0-9]+/, "_").gsub(/\A_+|_+\z/, "")
          slug = fallback if slug.empty?
          candidate = slug
          n = 2
          while @elements.key?(key_for(candidate))
            candidate = "#{slug}_#{n}"
            n += 1
          end
          candidate
        end

        def key_for(local_id)
          if @hierarchical && @scope_stack.last
            "#{@scope_stack.last}.#{local_id}"
          else
            local_id
          end
        end

        def current_parent_key
          @scope_stack.last
        end

        def inside_element?
          @scope_stack.any? { |key| @elements[key] && @elements[key].kind != :group }
        end

        def push_scope(key)
          @scope_stack.push(key)
        end

        def pop_scope
          @scope_stack.pop
        end

        def resolve_element(ref)
          return nil if ref.nil? || ref.empty?

          name = ref.to_s
          return @elements[@scope_stack.last] if name == "this" && @scope_stack.last
          return @elements[name] if @elements.key?(name)

          # Hierarchical/qualified references: try relative to the current scope.
          @scope_stack.reverse_each do |scope|
            candidate = "#{scope}.#{name}"
            return @elements[candidate] if @elements.key?(candidate)
          end

          matches = @elements.values.select do |e|
            e.local_id == name || e.key == name || e.key.end_with?(".#{name}")
          end
          return matches.first if matches.length == 1

          nil
        end

        def apply_property_setter(setter, args)
          element = nearest_real_element
          return unless element

          values = args.map { |t| string_or_word(t) }
          case setter
          when "name" then element.name = values.first.to_s
          when "description" then element.description = values.first.to_s
          when "technology" then element.technology = values.first.to_s
          when "tag", "tags" then element.tags.concat(values.flat_map { |v| split_tags(v) })
          when "url" then element.link = values.first.to_s
          end
        end

        def apply_group_property(args)
          element = nearest_real_element
          return unless element

          name = string_or_word(args.first)
          element.tags << "Group:#{name}" unless element.tags.include?("Group:#{name}")
        end

        def nearest_real_element
          @scope_stack.reverse_each do |key|
            element = @elements[key]
            return element if element && %i[person software_system container component custom deployment_node infrastructure_node].include?(element.kind)
          end
          nil
        end

        def parse_relationship_expression(rel_id)
          if %i[word string].include?(peek&.type)
            source = advance
            if %i[arrow no_arrow].include?(peek&.type)
              arrow = advance
              parse_relationship(source.value, rel_id, arrow.type == :no_arrow)
            else
              fail!("expected -> in relationship")
            end
          else
            fail!("expected relationship source")
          end
        end

        def parse_relationship(source_ref, rel_id, no_arrow = false)
          source_ref.nil? ? nil : Token.new(:word, source_ref, peek&.line)
          source = source_ref.nil? ? nearest_real_element : resolve_element(source_ref)
          target_token = peek
          target_ref = advance
          unless target_token && %i[word string].include?(target_token.type)
            fail!("expected relationship target", target_token)
          end
          target = target_ref.value == "this" ? nearest_real_element : resolve_element(target_ref.value)
          args = take_header_tokens
          skip_optional_block
          return if no_arrow || source.nil? || target.nil?

          strings = args.map { |t| string_or_word(t) }
          rel = Relationship.new(
            key: rel_id, source: source.key, target: target.key,
            description: strings[0].to_s, technology: strings[1].to_s,
            tags: (strings[2..] || []).flat_map { |t| split_tags(t) }
          )
          @relationships << rel
        end

        def parse_relationship_options(_args)
          # consume a relationship properties block, ignoring its contents
          return unless token_is?(:lbrace)

          depth = 0
          loop do
            token = advance
            break if token.nil?

            if token.type == :lbrace
              depth += 1
            elsif token.type == :rbrace
              depth -= 1
              break if depth <= 0
            end
          end
        end

        # --- views ---------------------------------------------------------

        def parse_views_body
          loop do
            skip_newlines
            break if peek.nil? || token_is?(:rbrace)

            token = peek
            kind = token.type == :word ? VIEW_KINDS[token.value.downcase] : nil
            if kind
              advance
              parse_view(kind)
            elsif token.type == :word && %w[styles theme themes].include?(token.value.downcase)
              advance
              skip_statement
            elsif token.type == :word && token.value.start_with?("!")
              advance
              handle_directive(token.value.downcase, consume_to_line: true)
            else
              skip_statement
            end
          end
        end

        def parse_view(kind)
          header = take_header_tokens
          scope = nil
          environment = nil
          key = nil
          description = nil
          remaining = header.dup
          if %i[system_context container component dynamic].include?(kind)
            scope_token = remaining.shift
            scope = scope_token && scope_token.type == :word ? scope_token.value : nil
            key_token = remaining.shift
            key = string_or_word(key_token) if key_token
            desc_token = remaining.shift
            description = string_or_word(desc_token) if desc_token
          elsif kind == :deployment
            scope = string_or_word(remaining.shift)
            environment = string_or_word(remaining.shift)
            key = string_or_word(remaining.shift) if remaining[0]
            description = string_or_word(remaining[1]) if remaining[1]
          elsif kind == :system_landscape
            key = string_or_word(remaining.shift) if remaining[0]
            description = string_or_word(remaining[1]) if remaining[1]
          elsif kind == :filtered
            # filtered <base> include|exclude <expressions>
            remaining.shift
            remaining.shift
            key = nil
            description = nil
          end
          view = ViewSpec.new(
            kind: kind, scope: scope, key: key, description: description,
            includes: [], excludes: [], dynamic: [], auto_layout: false
          )
          parse_view_block(view, environment)
          @views << view
        end

        def parse_view_block(view, _environment)
          @view = view
          parse_block do
            loop do
              skip_newlines
              break if peek.nil? || token_is?(:rbrace)

              token = peek
              word = token.type == :word ? token.value.downcase : ""
              if word == "include"
                advance
                view.includes << take_header_tokens
              elsif word == "exclude"
                advance
                view.excludes << take_header_tokens
              elsif word == "autolayout"
                advance
                view.auto_layout = true
                take_header_tokens
              elsif %w[title description].include?(word)
                advance
                take_header_tokens
              elsif %w[styles properties].include?(word)
                advance
                skip_statement
              elsif token.type == :arrow
                advance
                parse_dynamic_relationship(view, nil)
              elsif word != "" && peek(1)&.type == :arrow
                source = advance.value
                advance
                parse_dynamic_relationship(view, source)
              elsif %w[animation animationstep render default theme themes].include?(word)
                advance
                skip_statement
              else
                skip_statement
              end
            end
          end
        ensure
          @view = nil
        end

        def parse_dynamic_relationship(view, source_ref)
          target_token = advance
          return unless target_token

          args = take_header_tokens
          source = source_ref.nil? ? nearest_real_element : resolve_element(source_ref)
          target = target_token.value == "this" ? nearest_real_element : resolve_element(target_token.value)
          strings = args.map { |t| string_or_word(t) }
          return unless source && target

          view.dynamic << {
            source: source.key,
            target: target.key,
            description: strings[0].to_s,
            technology: strings[1].to_s,
          }
          skip_optional_block
        end

        # --- directives and skipping --------------------------------------

        def handle_directive(directive, consume_to_line:)
          rest = take_header_tokens
          directive = directive.downcase
          case directive
          when "!identifiers"
            @hierarchical = rest.first&.value == "hierarchical"
          when "!impliedrelationships"
            nil
          when "!const", "!constant", "!var"
            name = rest[0]&.value
            value = rest[1..]&.map { |t| string_or_word(t) }&.join(" ")
            @variables[name] = value if name
          when "!docs", "!adrs", "!decisions"
            nil
          when "!components"
            # Source scanning generates components at runtime; skip the block.
            if token_is?(:lbrace)
              advance
              skip_balanced_block
            end
          when "!include", "!script", "!plugin", "!element", "!elements", "!relationship", "!relationships"
            fail!("directive #{directive} is not supported")
          end
          skip_newlines if consume_to_line == false
        end

        def skip_statement
          loop do
            token = peek
            break if token.nil?

            if token.type == :newline
              advance
              break
            elsif token.type == :rbrace
              break
            elsif token.type == :lbrace
              advance
              skip_balanced_block
              break
            else
              advance
            end
          end
        end

        def skip_optional_block
          return unless token_is?(:lbrace)

          advance
          if block_given?
            yield
            expect!(:rbrace)
            skip_newlines
          else
            skip_balanced_block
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
          skip_newlines
        end

        def parse_block
          expect!(:lbrace)
          yield
          expect!(:rbrace)
          skip_newlines
        end

        # --- rendering -----------------------------------------------------

        def renderable_view
          @views.find { |v| %i[system_landscape system_context container component dynamic].include?(v.kind) } ||
            ViewSpec.new(kind: :system_landscape, scope: nil, key: nil, description: nil,
                         includes: [], excludes: [], dynamic: [], auto_layout: false)
        end

        def render_view(view)
          lines = [VIEW_HEADERS.fetch(view.kind)]
          title = view_title(view)
          lines << "title #{title}" unless title.empty?
          visible = visible_keys(view)
          if view.kind == :dynamic && !view.dynamic.empty?
            render_dynamic(lines, view, visible)
          else
            render_static(lines, view, visible)
          end
          lines.join("\n") + "\n"
        end

        def view_title(view)
          desc = view.description.to_s
          return clean_title(desc) unless desc.empty?

          name = @workspace_name.to_s
          return clean_title(name) unless name.empty?

          "Structurizr diagram"
        end

        def clean_title(value)
          value.to_s.gsub(/\r\n?|\n/, " ").gsub(/[[:cntrl:]]/, " ").strip
        end

        def render_static(lines, view, visible)
          ordered = ordered_visible(view, visible)
          aliases = alias_map(ordered + boundary_elements(view, visible))
          tree = build_boundary_tree(view, ordered)
          emit_elements_and_boundaries(lines, tree, 0, aliases)
          emit_relationships(lines, view, visible, aliases)
        end

        def render_dynamic(lines, view, visible)
          ordered = ordered_visible(view, visible)
          aliases = alias_map(ordered + boundary_elements(view, visible))
          tree = build_boundary_tree(view, ordered)
          emit_elements_and_boundaries(lines, tree, 0, aliases)
          view.dynamic.each do |rel|
            next unless aliases[rel[:source]] && aliases[rel[:target]]

            lines << "Rel(#{aliases[rel[:source]]}, #{aliases[rel[:target]]}, #{mermaid_string(rel[:description])}, #{mermaid_string(rel[:technology])})"
          end
        end

        def emit_relationships(lines, _view, visible, aliases)
          @relationships.each do |rel|
            next unless visible.include?(rel.source) && visible.include?(rel.target)

            src = aliases[rel.source]
            dst = aliases[rel.target]
            next unless src && dst

            lines << "Rel(#{src}, #{dst}, #{mermaid_string(rel.description)}, #{mermaid_string(rel.technology)})"
          end
        end

        def ordered_visible(view, visible)
          @elements.values.select { |e| visible.include?(e.key) && renderable_element?(e, view) }.map(&:key)
        end

        def renderable_element?(element, _view)
          %i[person software_system container component custom].include?(element.kind)
        end

        def boundary_elements(view, _visible)
          keys = @elements.values.select { |e| %i[group enterprise].include?(e.kind) }.map(&:key)
          if %i[container component].include?(view.kind)
            scope = resolve_element(view.scope)
            keys << scope.key if scope
          end
          keys
        end

        def build_boundary_tree(view, ordered_keys)
          root = new_boundary_node(nil, nil, nil, nil)
          ordered_keys.each do |key|
            element = @elements[key]
            path = boundary_path_for(element, view)
            node = root
            path.each do |boundary|
              node = node[:children].find { |c| c[:key] == boundary[:key] } ||
                add_boundary_node(node, boundary)
            end
            node[:elements] << key
          end
          root
        end

        def new_boundary_node(kind, key, label, boundary_type)
          { kind: kind, key: key, label: label, type: boundary_type, children: [], elements: [] }
        end

        def add_boundary_node(parent, boundary)
          node = new_boundary_node(boundary[:kind], boundary[:key], boundary[:label], boundary[:type])
          parent[:children] << node
          node
        end

        def boundary_path_for(element, view)
          ancestors = ancestor_chain(element)
          paths = []
          if view.kind == :container && view.scope
            scope = resolve_element(view.scope)
            if scope && ancestor_keys(element).include?(scope.key)
              paths.concat(group_boundaries(ancestors, scope.key))
              paths.unshift({ kind: :system, key: scope.key, label: scope.name, type: "System_Boundary" })
            end
          elsif view.kind == :component && view.scope
            scope = resolve_element(view.scope)
            if scope && ancestor_keys(element).include?(scope.key)
              paths.concat(group_boundaries(ancestors, scope.key))
              paths.unshift({ kind: :container, key: scope.key, label: scope.name, type: "Boundary" })
            end
          end
          if paths.empty?
            paths.concat(group_boundaries(ancestors, nil))
          end
          paths
        end

        def group_boundaries(ancestors, stop_key)
          scoped = ancestors
          if stop_key
            index = ancestors.index { |a| a.key == stop_key }
            scoped = index ? ancestors[(index + 1)..].to_a : []
          end
          result = []
          scoped.each do |ancestor|
            if ancestor.kind == :group
              result << { kind: :group, key: ancestor.key, label: ancestor.name, type: "Boundary" }
            elsif ancestor.kind == :enterprise
              result << { kind: :enterprise, key: ancestor.key, label: ancestor.name, type: "Enterprise_Boundary" }
            end
          end
          result
        end

        def ancestor_chain(element)
          chain = []
          current = element.parent_key ? @elements[element.parent_key] : nil
          while current
            chain << current
            current = current.parent_key ? @elements[current.parent_key] : nil
          end
          chain.reverse
        end

        def ancestor_keys(element)
          ancestor_chain(element).map(&:key)
        end

        def alias_map(keys)
          map = {}
          used = {}
          keys.compact.each do |key|
            base = alias_base(key)
            candidate = base
            n = 2
            while used[candidate]
              candidate = "#{base}_#{n}"
              n += 1
            end
            used[candidate] = true
            map[key] = candidate
          end
          map
        end

        def alias_base(key)
          raw = key.to_s.gsub(/[^A-Za-z0-9_]/, "_")
          raw = "n_#{raw}" if raw.empty? || raw.match?(/\A[0-9]/)
          raw
        end

        def emit_elements_and_boundaries(lines, node, depth, aliases)
          indent = "  " * depth
          node[:elements].each do |key|
            element = @elements[key]
            line = element_statement(element, aliases)
            lines << "#{indent}#{line}" if line
          end
          node[:children].each do |child|
            label = child[:label].to_s
            lines << "#{indent}#{child[:type]}(#{aliases[child[:key]]}, #{mermaid_string(label)}) {"
            emit_elements_and_boundaries(lines, child, depth + 1, aliases)
            lines << "#{indent}}"
          end
        end

        def element_statement(element, aliases)
          alias_name = aliases[element.key]
          return nil unless alias_name

          case element.kind
          when :person
            type = external?(element) ? "Person_Ext" : "Person"
            "#{type}(#{alias_name}, #{mermaid_string(element.name)}, #{mermaid_string(element.description)})"
          when :software_system
            type = system_type(element)
            "#{type}(#{alias_name}, #{mermaid_string(element.name)}, #{mermaid_string(element.description)})"
          when :container
            type = container_type(element)
            "#{type}(#{alias_name}, #{mermaid_string(element.name)}, #{mermaid_string(element.technology)}, #{mermaid_string(element.description)})"
          when :component
            "Component(#{alias_name}, #{mermaid_string(element.name)}, #{mermaid_string(element.technology)}, #{mermaid_string(element.description)})"
          when :custom
            "Component(#{alias_name}, #{mermaid_string(element.name)}, #{mermaid_string(element.technology)}, #{mermaid_string(element.description)})"
          end
        end

        def external?(element)
          element.tags.any? { |t| t.match?(/\Aexternal\z/i) }
        end

        def database?(element)
          element.tags.any? { |t| t.match?(/database|\Adb\z/i) } ||
            element.technology.to_s.match?(/database|postgres|mysql|sqlite|mongo|sql\b/i)
        end

        def queue?(element)
          element.tags.any? { |t| t.match?(/queue|broker|kafka|rabbit/i) }
        end

        def system_type(element)
          ext = external?(element)
          if database?(element)
            ext ? "SystemDb_Ext" : "SystemDb"
          elsif ext
            "System_Ext"
          else
            "System"
          end
        end

        def container_type(element)
          if queue?(element)
            "ContainerQueue"
          elsif database?(element)
            "ContainerDb"
          else
            "Container"
          end
        end

        def mermaid_string(value)
          str = value.to_s.gsub(/\r\n?|\n/, " ").gsub('"', "'")
          str = str.gsub(/[[:cntrl:]]/, " ").strip
          %("#{str}")
        end

        def visible_keys(view)
          visible = Set.new
          default = default_elements(view)
          view.includes.each do |tokens|
            if tokens.empty?
              next
            end

            tokens.each do |token|
              ref = string_or_word(token)
              if ref == "*"
                visible.merge(default)
              elsif ref == "*?"
                visible.merge(default_elements(view, greedy: false))
              elsif ref.start_with?("element==")
                kind = ref.split("==", 2).last
                visible.merge(elements_of_type(kind))
              elsif ref.start_with?("tag==")
                tag = ref.split("==", 2).last
                visible.merge(@elements.values.select { |e| e.tags.any? { |t| t.casecmp?(tag) } }.map(&:key))
              else
                target = resolve_element(ref)
                visible.merge(expand_reference(target)) if target
              end
            end
          end
          visible.merge(default) if view.includes.empty?
          view.excludes.each do |tokens|
            tokens.each do |token|
              ref = string_or_word(token)
              if ref == "*"
                visible.clear
                next
              end
              target = resolve_element(ref)
              next unless target

              remove_reference(visible, target)
            end
          end
          visible
        end

        def expand_reference(target)
          keys = [target.key]
          keys.concat(@elements.values.select { |e| ancestor_keys(e).include?(target.key) && renderable_element?(e, nil) }.map(&:key)) if %i[group enterprise].include?(target.kind)
          keys
        end

        def remove_reference(visible, target)
          if %i[group enterprise].include?(target.kind)
            @elements.each do |key, element|
              visible.delete(key) if ancestor_keys(element).include?(target.key)
            end
          else
            visible.delete(target.key)
          end
        end

        def elements_of_type(kind)
          case kind.downcase
          when "person" then @elements.values.select { |e| e.kind == :person }
          when "softwaresystem" then @elements.values.select { |e| e.kind == :software_system }
          when "container" then @elements.values.select { |e| e.kind == :container }
          when "component" then @elements.values.select { |e| e.kind == :component }
          when "custom" then @elements.values.select { |e| e.kind == :custom }
          else []
          end.map(&:key)
        end

        def default_elements(view, greedy: true)
          keys = Set.new
          case view.kind
          when :system_landscape
            @elements.each_value do |e|
              keys << e.key if %i[person software_system custom].include?(e.kind)
            end
          when :system_context
            scope = resolve_element(view.scope)
            return keys unless scope

            keys << scope.key
            keys.merge(neighbour_keys(scope, %i[person software_system custom], greedy))
          when :container
            scope = resolve_element(view.scope)
            return keys unless scope

            @elements.each_value do |e|
              keys << e.key if e.kind == :container && ancestor_keys(e).include?(scope.key)
            end
            if greedy
              keys.dup.each do |key|
                element = @elements[key]
                keys.merge(neighbour_keys(element, %i[person software_system container custom], true))
              end
            end
          when :component
            scope = resolve_element(view.scope)
            return keys unless scope

            @elements.each_value do |e|
              keys << e.key if e.kind == :component && ancestor_keys(e).include?(scope.key)
            end
            if greedy
              keys.dup.each do |key|
                element = @elements[key]
                keys.merge(neighbour_keys(element, %i[person software_system container component custom], true))
              end
            end
          when :dynamic
            scope = resolve_element(view.scope)
            if scope
              keys << scope.key
              keys.merge(neighbour_keys(scope, %i[person software_system container component custom], true))
            end
            view.dynamic.each { |rel| keys << rel[:source] << rel[:target] }
          end
          keys
        end

        def neighbour_keys(element, kinds, _greedy)
          keys = Set.new
          @relationships.each do |rel|
            other = if rel.source == element.key
                      rel.target
                    elsif rel.target == element.key
                      rel.source
                    end
            next unless other

            other_element = @elements[other]
            next unless other_element && kinds.include?(other_element.kind)

            keys << other
          end
          keys
        end
      end
    end
  end
end
# rubocop:enable Layout/LineLength, Metrics, Performance/CollectionLiteralInLoop, Lint/HashCompareByIdentity, Lint/DuplicateBranch, Naming/MethodParameterName, Style/OptionalBooleanParameter, Style/StringConcatenation, Style/RedundantInterpolation, Performance/DeletePrefix, Style/SafeNavigation, Style/CaseLikeIf

Etassia::Notation.register(Etassia::Notation::Structurizr)
