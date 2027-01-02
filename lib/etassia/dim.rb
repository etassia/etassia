# frozen_string_literal: true

require "json"
require "lutaml/model"

module Etassia
  # The Diagram Interchange Model (DIM): the interchange between
  # model-holding tools (a schema documentation generator, a UML
  # repository browser) and the engine. A tool walks its own model,
  # builds a Dim::Document, and hands it to the engine — the guide is
  # etassia/docs emitter-guide.md, the specification dim/SPEC.md, the
  # wire contracts dim-0.1.schema.json and dim-0.2.schema.json.
  #
  # This model speaks DIM 0.2 and reads DIM 0.1 documents unchanged:
  # new documents default to 0.2, `Document.parse` accepts 0.1 and 0.2,
  # and any other version is rejected with UnsupportedError. Field
  # validation is closed per version: an unknown member, or a DIM 0.2
  # member under a 0.1 stamp, is rejected.
  #
  # Validation split: this model validates what an EMITTER must get
  # right — the version, the notation shape, the node and edge
  # formations, the edge styles, the content roles, the required
  # identifiers. The engine remains the strict gatekeeper of the wire
  # contract (layout, rendering, SVG output).
  module Dim
    VERSION = "0.2"
    SUPPORTED_VERSIONS = %w[0.1 0.2].freeze
    NOTATION_PATTERN = /\A[a-z][a-z0-9_-]*\z/
    EDGE_STYLES = %w[association generalization composition dependency
                     reference].freeze
    CONTENT_ROLES = %w[title member stereotype note].freeze
    NODE_SHAPES = %w[rect rounded ellipse].freeze
    NODE_STROKES = %w[solid dashed].freeze
    NODE_BARS = %w[none left right].freeze
    NODE_FRAMES = %w[none solid dashed].freeze
    LINE_STYLES = %w[solid dashed thick].freeze
    END_GLYPHS = %w[none open-circle open-arrow].freeze
    LABEL_PLACEMENTS = %w[source middle target].freeze
    LABEL_SIDES = %w[above below left right].freeze
    PORT_SIDES = %w[NORTH SOUTH EAST WEST UNDEFINED].freeze

    DOCUMENT_FIELDS = {
      "0.1" => %w[dim notation graph].freeze,
      "0.2" => %w[dim notation title description graph].freeze,
    }.freeze
    GRAPH_FIELDS = %w[id children edges layoutOptions].freeze
    NODE_FIELDS = {
      "0.1" => %w[id x y width height content children ports
                  layoutOptions].freeze,
      "0.2" => %w[id x y width height content children ports layoutOptions
                  shape stroke bars frame divider link].freeze,
    }.freeze
    EDGE_FIELDS = {
      "0.1" => %w[id sources targets label style sections
                  layoutOptions].freeze,
      "0.2" => %w[id sources targets label labels style line ends link
                  sections layoutOptions].freeze,
    }.freeze
    CONTENT_FIELDS = %w[kind text role].freeze
    EDGE_LABEL_FIELDS = %w[text].freeze
    LABEL_FIELDS = %w[text placement side offset role width height].freeze
    LINK_FIELDS = %w[href title target].freeze
    PORT_FIELDS = %w[id x y width height side index].freeze
    EDGE_END_FIELDS = %w[source target].freeze
    SECTION_FIELDS = %w[id startPoint endPoint bendPoints incomingShape
                        outgoingShape].freeze
    POINT_FIELDS = %w[x y].freeze

    class Error < StandardError; end

    # The document names a DIM version this model cannot speak.
    class UnsupportedError < Error; end

    module_function

    def guard_enum!(value, allowed, what)
      return if value.nil? || allowed.include?(value)

      raise Error,
            "#{what} #{value.inspect} is not one of #{allowed.join(', ')}"
    end

    def guard_layout_options!(options)
      bad = (options || {}).find do |key, value|
        !key.is_a?(String) || !value.is_a?(String)
      end
      return if bad.nil?

      raise Error,
            "layout option #{bad.first.inspect} must map " \
            "a String to a String"
    end

    # A label block inside a node: what the node shows, and what the
    # block means — the styling vocabulary the renderer maps to its
    # theme.
    class ContentBlock < Lutaml::Model::Serializable
      attribute :kind, :string, default: "label"
      attribute :text, :string
      attribute :role, :string, default: "member"

      json do
        map "kind", to: :kind, render_default: true
        map "text", to: :text
        map "role", to: :role, render_default: true
      end

      def validate!
        guard_kind!
        guard_text!
        guard_role!
      end

      def guard_kind!
        return if kind == "label"

        raise Error, "content block kind must be \"label\", got #{kind.inspect}"
      end

      def guard_text!
        return if text.is_a?(String) && !text.empty?

        raise Error, "content block text is required"
      end

      def guard_role!
        return if CONTENT_ROLES.include?(role)

        raise Error,
              "content role #{role.inspect} is not one of " \
              "#{CONTENT_ROLES.join(', ')}"
      end
    end

    # A coordinate on the drawing surface (layout output, and the
    # endpoints and bend points of an edge section).
    class Point < Lutaml::Model::Serializable
      attribute :x, :float
      attribute :y, :float

      json do
        map "x", to: :x
        map "y", to: :y
      end

      def validate!
        return if x.is_a?(Numeric) && y.is_a?(Numeric)

        raise Error, "point requires numeric x and y"
      end
    end

    # One routed segment of an edge: layout output carried so a
    # laid-out document round-trips; ignored by the engine on input.
    class Section < Lutaml::Model::Serializable
      attribute :id, :string
      attribute :start_point, Point
      attribute :end_point, Point
      attribute :bend_points, Point, collection: true, default: -> { [] }
      attribute :incoming_shape, :string
      attribute :outgoing_shape, :string

      json do
        map "id", to: :id
        map "startPoint", to: :start_point
        map "endPoint", to: :end_point
        map "bendPoints", to: :bend_points
        map "incomingShape", to: :incoming_shape
        map "outgoingShape", to: :outgoing_shape
      end

      def validate!
        guard_id!
        guard_points!
        Array(bend_points).each(&:validate!)
      end

      def guard_id!
        return unless id.nil? || id.to_s.empty?

        raise Error, "edge section id is required"
      end

      def guard_points!
        unless start_point.is_a?(Point) && end_point.is_a?(Point)
          raise Error, "edge section #{id} needs startPoint and endPoint"
        end

        start_point.validate!
        end_point.validate!
      end
    end

    # The DIM 0.1 single edge label: its text rides the route midpoint.
    class EdgeLabel < Lutaml::Model::Serializable
      attribute :text, :string

      json do
        map "text", to: :text
      end

      def validate!
        return if text.is_a?(String) && !text.empty?

        raise Error, "edge label text is required"
      end
    end

    # A DIM 0.2 positioned edge label: where along the route it sits,
    # which side, and its optional semantic role and measured size.
    class Label < Lutaml::Model::Serializable
      attribute :text, :string
      attribute :placement, Lutaml::Model::Type::Union,
                union_member_types: %i[float string]
      attribute :side, :string
      attribute :offset, :float
      attribute :role, :string
      attribute :width, :float
      attribute :height, :float

      json do
        map "text", to: :text
        map "placement", to: :placement
        map "side", to: :side
        map "offset", to: :offset
        map "role", to: :role
        map "width", to: :width
        map "height", to: :height
      end

      def validate!
        guard_text!
        guard_placement!
        Dim.guard_enum!(side, LABEL_SIDES, "label side")
        guard_dimension!(width, "width")
        guard_dimension!(height, "height")
      end

      def guard_text!
        return if text.is_a?(String) && !text.empty?

        raise Error, "edge label text is required"
      end

      def guard_placement!
        return if placement.nil? || valid_placement?

        raise Error,
              "label placement #{placement.inspect} must be source, " \
              "middle, target or a number in 0..1"
      end

      def valid_placement?
        case placement
        when String then LABEL_PLACEMENTS.include?(placement)
        when Numeric then placement.between?(0, 1)
        else false
        end
      end

      def guard_dimension!(value, name)
        return if value.nil? || value >= 0

        raise Error, "label #{name} must be a non-negative number"
      end
    end

    # A hyperlink wrapping a node's or an edge's ink in an SVG anchor.
    # Callbacks are never executed; a link is a plain href.
    class Link < Lutaml::Model::Serializable
      attribute :href, :string
      attribute :title, :string
      attribute :target, :string

      json do
        map "href", to: :href
        map "title", to: :title
        map "target", to: :target
      end

      def validate!
        return if href.is_a?(String) && !href.empty?

        raise Error, "link href is required"
      end
    end

    # A fixed connection point on a node's boundary (ELK JSON ports).
    class Port < Lutaml::Model::Serializable
      attribute :id, :string
      attribute :x, :float
      attribute :y, :float
      attribute :width, :float
      attribute :height, :float
      attribute :side, :string
      attribute :index, :integer

      json do
        map "id", to: :id
        map "x", to: :x
        map "y", to: :y
        map "width", to: :width
        map "height", to: :height
        map "side", to: :side
        map "index", to: :index
      end

      def validate!
        guard_id!
        Dim.guard_enum!(side, PORT_SIDES, "port side")
      end

      def guard_id!
        return unless id.nil? || id.to_s.empty?

        raise Error, "port id is required"
      end
    end

    # The endpoint glyphs of a DIM 0.2 edge; an omitted glyph is "none".
    class EdgeEnds < Lutaml::Model::Serializable
      attribute :source, :string
      attribute :target, :string

      json do
        map "source", to: :source
        map "target", to: :target
      end

      def validate!
        guard_glyph!(source, "source")
        guard_glyph!(target, "target")
      end

      def guard_glyph!(value, name)
        return if value.nil? || END_GLYPHS.include?(value)

        raise Error,
              "edge end #{name} #{value.inspect} is not one of " \
              "#{END_GLYPHS.join(', ')}"
      end
    end

    # A node: one shape on the canvas. Width and height are the
    # emitter's honest size estimate; the engine places the node.
    # Shape, stroke, bars, frame and divider name the DIM 0.2 drawn
    # formation; a nil value means the format's default.
    class Node < Lutaml::Model::Serializable
      attribute :id, :string
      attribute :x, :float
      attribute :y, :float
      attribute :width, :float
      attribute :height, :float
      attribute :content, ContentBlock, collection: true, default: -> { [] }
      attribute :children, Node, collection: true, default: -> { [] }
      attribute :ports, Port, collection: true, default: -> { [] }
      attribute :layout_options, :hash, default: -> { {} }
      attribute :shape, :string
      attribute :stroke, :string
      attribute :bars, :string
      attribute :frame, :string
      attribute :divider, :boolean
      attribute :link, Link

      json do
        map "id", to: :id
        map "x", to: :x
        map "y", to: :y
        map "width", to: :width
        map "height", to: :height
        map "content", to: :content
        map "children", to: :children
        map "ports", to: :ports
        map "layoutOptions", to: :layout_options
        map "shape", to: :shape
        map "stroke", to: :stroke
        map "bars", to: :bars
        map "frame", to: :frame
        map "divider", to: :divider
        map "link", to: :link
      end

      def validate!
        guard_id!
        guard_formation!
        Dim.guard_layout_options!(layout_options)
        validate_parts!
      end

      # Whether this node (or a descendant) uses a DIM 0.2 member.
      def uses_dim_02_fields?
        node_formation? || Array(children).any?(&:uses_dim_02_fields?)
      end

      def node_formation?
        [shape, stroke, bars, frame, divider, link].any? { |v| !v.nil? }
      end

      def guard_id!
        return unless id.nil? || id.to_s.empty?

        raise Error, "node id is required"
      end

      def guard_formation!
        Dim.guard_enum!(shape, NODE_SHAPES, "node shape")
        Dim.guard_enum!(stroke, NODE_STROKES, "node stroke")
        Dim.guard_enum!(bars, NODE_BARS, "node bars")
        Dim.guard_enum!(frame, NODE_FRAMES, "node frame")
      end

      def validate_parts!
        Array(content).each(&:validate!)
        Array(children).each(&:validate!)
        Array(ports).each(&:validate!)
        link&.validate!
      end
    end

    # An edge: a relationship with a semantic intent. The style is what
    # the renderer draws, not how it draws it; the DIM 0.2 line, ends
    # and labels refine the drawn formation.
    class Edge < Lutaml::Model::Serializable
      attribute :id, :string
      attribute :sources, :string, collection: true
      attribute :targets, :string, collection: true
      attribute :style, :string
      attribute :line, :string
      attribute :ends, EdgeEnds
      attribute :label, EdgeLabel
      attribute :labels, Label, collection: true, default: -> { [] }
      attribute :link, Link
      attribute :sections, Section, collection: true, default: -> { [] }
      attribute :layout_options, :hash, default: -> { {} }

      json do
        map "id", to: :id
        map "sources", to: :sources
        map "targets", to: :targets
        map "style", to: :style
        map "line", to: :line
        map "ends", to: :ends
        map "label", to: :label
        map "labels", to: :labels
        map "link", to: :link
        map "sections", to: :sections
        map "layoutOptions", to: :layout_options
      end

      def validate!
        guard_id!
        guard_endpoints!
        guard_style!
        guard_line!
        Dim.guard_layout_options!(layout_options)
        validate_parts!
      end

      # Whether this edge uses a DIM 0.2 member.
      def uses_dim_02_fields?
        !line.nil? || !ends.nil? || !Array(labels).empty? || !link.nil?
      end

      def guard_id!
        return unless id.nil? || id.to_s.empty?

        raise Error, "edge id is required"
      end

      def guard_endpoints!
        if Array(sources).empty?
          raise Error,
                "edge #{id} needs at least one source"
        end
        return unless Array(targets).empty?

        raise Error, "edge #{id} needs at least one target"
      end

      def guard_style!
        Dim.guard_enum!(style, EDGE_STYLES, "edge style")
      end

      def guard_line!
        Dim.guard_enum!(line, LINE_STYLES, "edge line")
      end

      def validate_parts!
        ends&.validate!
        label&.validate!
        Array(labels).each(&:validate!)
        link&.validate!
        Array(sections).each(&:validate!)
      end
    end

    # The graph: nodes, edges, and the layout options that steer the
    # engine. The emitter never sets an x or a y.
    class Graph < Lutaml::Model::Serializable
      attribute :id, :string
      attribute :layout_options, :hash, default: -> { {} }
      attribute :children, Node, collection: true, default: -> { [] }
      attribute :edges, Edge, collection: true, default: -> { [] }

      json do
        map "id", to: :id
        map "layoutOptions", to: :layout_options
        map "children", to: :children
        map "edges", to: :edges
      end

      def validate!
        guard_id!
        Dim.guard_layout_options!(layout_options)
        Array(children).each(&:validate!)
        Array(edges).each(&:validate!)
      end

      def guard_id!
        return unless id.nil? || id.to_s.empty?

        raise Error, "graph id is required"
      end
    end

    # The document: the version, the notation the view expresses, the
    # optional DIM 0.2 title/description metadata, and the graph. Render
    # hands the serialized document to the engine through the native gem;
    # the drawing that comes back is a function of the document and the
    # engine's version triple.
    class Document < Lutaml::Model::Serializable
      attribute :dim, :string, default: VERSION
      attribute :notation, :string
      attribute :title, :string
      attribute :description, :string
      attribute :graph, Graph

      json do
        map "dim", to: :dim, render_default: true
        map "notation", to: :notation
        map "title", to: :title
        map "description", to: :description
        map "graph", to: :graph
      end

      class << self
        def parse(json_string)
          raw = JSON.parse(json_string)
          guard_documented_version(raw)
          guard_documented_fields(raw)
          document = from_json(json_string)
          document.validate!
          document
        end

        def guard_documented_version(raw)
          return if raw.is_a?(Hash) &&
            SUPPORTED_VERSIONS.include?(raw["dim"])

          version = raw.is_a?(Hash) ? raw["dim"] : nil
          raise UnsupportedError,
                "DIM version #{version.inspect} is not supported; " \
                "this model speaks #{SUPPORTED_VERSIONS.join(' and ')}"
        end

        # Closed-field validation of the raw document against the
        # vocabulary of its DIM version: unknown members and DIM 0.2
        # members under a 0.1 stamp are rejected before mapping.
        def guard_documented_fields(raw)
          version = raw["dim"]
          guard_keys!(raw, DOCUMENT_FIELDS.fetch(version), "document",
                      version)
          graph = raw["graph"]
          guard_graph_fields(graph, version) if graph.is_a?(Hash)
        end

        def guard_graph_fields(graph, version)
          guard_keys!(graph, GRAPH_FIELDS, "graph", version)
          Array(graph["children"]).each do |node|
            guard_node_fields(node, version) if node.is_a?(Hash)
          end
          Array(graph["edges"]).each do |edge|
            guard_edge_fields(edge, version) if edge.is_a?(Hash)
          end
        end

        def guard_node_fields(node, version)
          subject = "node #{node['id'].inspect}"
          guard_keys!(node, NODE_FIELDS.fetch(version), subject, version)
          guard_content_fields(node["content"], version)
          guard_child_fields(node["children"], version)
          guard_port_fields(node["ports"], version)
          guard_link_fields(node["link"], version)
        end

        def guard_content_fields(blocks, version)
          Array(blocks).each do |block|
            next unless block.is_a?(Hash)

            guard_keys!(block, CONTENT_FIELDS, "content block", version)
          end
        end

        def guard_child_fields(children, version)
          Array(children).each do |child|
            guard_node_fields(child, version) if child.is_a?(Hash)
          end
        end

        def guard_port_fields(ports, version)
          Array(ports).each do |port|
            guard_keys!(port, PORT_FIELDS, "port", version) if
              port.is_a?(Hash)
          end
        end

        def guard_edge_fields(edge, version)
          subject = "edge #{edge['id'].inspect}"
          guard_keys!(edge, EDGE_FIELDS.fetch(version), subject, version)
          guard_edge_label_fields(edge, version)
          guard_edge_ends_field(edge["ends"], version)
          guard_link_fields(edge["link"], version)
          guard_edge_section_fields(edge["sections"], version)
        end

        def guard_edge_label_fields(edge, version)
          if edge["label"].is_a?(Hash)
            guard_keys!(edge["label"], EDGE_LABEL_FIELDS, "edge label",
                        version)
          end
          Array(edge["labels"]).each do |label|
            next unless label.is_a?(Hash)

            guard_keys!(label, LABEL_FIELDS, "edge label", version)
          end
        end

        def guard_edge_ends_field(ends, version)
          return unless ends.is_a?(Hash)

          guard_keys!(ends, EDGE_END_FIELDS, "edge ends", version)
        end

        def guard_edge_section_fields(sections, version)
          Array(sections).each do |section|
            guard_section_fields(section, version) if section.is_a?(Hash)
          end
        end

        def guard_section_fields(section, version)
          guard_keys!(section, SECTION_FIELDS, "edge section", version)
          guard_point_fields(section["startPoint"], version)
          guard_point_fields(section["endPoint"], version)
          Array(section["bendPoints"]).each do |point|
            guard_point_fields(point, version)
          end
        end

        def guard_point_fields(point, version)
          return unless point.is_a?(Hash)

          guard_keys!(point, POINT_FIELDS, "point", version)
        end

        def guard_link_fields(link, version)
          return unless link.is_a?(Hash)

          guard_keys!(link, LINK_FIELDS, "link", version)
        end

        def guard_keys!(value, allowed, subject, version)
          return unless value.is_a?(Hash)

          unknown = value.keys - allowed
          return if unknown.empty?

          raise Error,
                "#{subject} has unknown field(s) for DIM #{version}: " \
                "#{unknown.join(', ')}"
        end
      end

      def validate!
        guard_version!
        guard_notation!
        raise Error, "graph is required" unless graph.is_a?(Graph)

        guard_version_vocabulary!
        graph.validate!
      end

      def guard_version!
        return if SUPPORTED_VERSIONS.include?(dim)

        raise UnsupportedError,
              "DIM version #{dim.inspect} is not supported; " \
              "this model speaks #{SUPPORTED_VERSIONS.join(' and ')}"
      end

      def guard_notation!
        return if notation.is_a?(String) && notation =~ NOTATION_PATTERN

        raise Error,
              "notation #{notation.inspect} must match " \
              "#{NOTATION_PATTERN.source}"
      end

      # A DIM 0.1 document must not use the DIM 0.2 members.
      def guard_version_vocabulary!
        return unless dim == "0.1"

        guard_document_vocabulary!
        Array(graph.children).each do |node|
          guard_node_vocabulary!(node)
        end
        Array(graph.edges).each do |edge|
          guard_edge_vocabulary!(edge)
        end
      end

      def guard_document_vocabulary!
        if !title.nil? || !description.nil?
          raise Error,
                "document title and description require DIM 0.2"
        end
      end

      def guard_node_vocabulary!(node)
        return unless node.uses_dim_02_fields?

        raise Error,
              "node #{node.id.inspect} uses DIM 0.2 fields under DIM 0.1"
      end

      def guard_edge_vocabulary!(edge)
        return unless edge.uses_dim_02_fields?

        raise Error,
              "edge #{edge.id.inspect} uses DIM 0.2 fields under DIM 0.1"
      end

      def render
        require "etassia/native"
        Etassia::Native.render_dim(to_json)
      rescue LoadError, Etassia::Native::Unavailable
        raise Error,
              "rendering DIM requires the native engine " \
              "(install a platform build of the etassia gem or set " \
              "#{Etassia::Native::LIBRARY_ENV})"
      end
    end
  end
end
