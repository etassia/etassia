# frozen_string_literal: true

require "lutaml/model"
require_relative "element"
require_relative "escaping"

module Etassia
  module Svg
    # SVG Document root element
    #
    # Represents the top-level <svg> element with namespace declarations,
    # viewBox, and dimension attributes. Contains all other SVG elements
    # as children.
    class Document < Lutaml::Model::Serializable
      SVG_NAMESPACE = "http://www.w3.org/2000/svg"
      XMLNS_NAMESPACE = "http://www.w3.org/2000/xmlns/"
      SVG_VERSION = "1.2"
      SVG_BASE_PROFILE = "tiny"

      attribute :width, :float
      attribute :height, :float
      attribute :view_box, :string
      attribute :version, :string
      attribute :base_profile, :string
      attribute :xmlns, :string
      attribute :overflow, :string
      # Root accessibility: every diagram is an image, and accTitle/accDescr
      # text becomes the document's title and description.
      attribute :role, :string
      attribute :accessibility_title, :string
      attribute :accessibility_description, :string
      attribute :children, Element, collection: true

      # Initialize document with calculated viewBox if not provided
      #
      # @param width [Numeric] Document width
      # @param height [Numeric] Document height
      # @param view_box [String] ViewBox specification
      # @param overflow [String, nil] SVG `overflow` presentation attribute,
      #   e.g. `'hidden'`. Omitted from the output when nil, which is every
      #   renderer but flowchart's today — see `Flowchart#render`.
      def initialize(
        width: nil, height: nil, view_box: nil, overflow: nil, **args
      )
        super(**args)
        self.width = width
        self.height = height
        self.view_box = view_box || calculate_view_box(width, height)
        self.version = SVG_VERSION
        self.base_profile = SVG_BASE_PROFILE
        self.xmlns = SVG_NAMESPACE
        self.overflow = overflow
        self.role ||= "img"
        self.children = []
      end

      # Add an element to the document
      #
      # @param element [Element] SVG element to add
      # @return [void]
      def add_element(element)
        children << element
      end

      alias << add_element

      # Generate SVG XML string
      #
      # @return [String] XML representation of the SVG document
      def to_xml
        parts = ["<svg"]
        parts.concat(document_xml_attributes)
        parts << ">"

        append_xml_children(parts)

        parts << "</svg>"
        parts.join("\n")
      end

      # String representation returns XML
      alias to_s to_xml

      private

      def document_xml_attributes
        document_attribute_pairs.each_with_object([]) do |(name, value), pairs|
          pairs << Escaping.attribute(name, value) unless value.nil?
        end
      end

      def document_attribute_pairs
        pairs = [
          ["width", width], ["height", height], ["viewBox", view_box],
          ["version", version], ["baseProfile", base_profile],
          ["xmlns", xmlns], ["overflow", overflow], ["role", role]
        ]
        if accessible?(accessibility_title)
          pairs << ["aria-labelledby", "chart-title"]
        end
        if accessible?(accessibility_description)
          pairs << ["aria-describedby", "chart-desc"]
        end
        pairs
      end

      def append_xml_children(parts)
        append_accessibility_children(parts)
        children.each do |child|
          parts << child.to_xml if child.respond_to?(:to_xml)
        end
      end

      def append_accessibility_children(parts)
        { "title" => accessibility_title, "desc" => accessibility_description }
          .each do |tag, value|
            next unless accessible?(value)

            parts << accessibility_element(tag, "chart-#{tag}", value)
          end
      end

      def accessibility_element(tag, id, value)
        escaped = Escaping.escape_text(value)
        %(<#{tag} id="#{id}">#{escaped}</#{tag}>)
      end

      def accessible?(value)
        !value.to_s.empty?
      end

      def calculate_view_box(width, height)
        return nil unless width && height

        "0 0 #{width} #{height}"
      end
    end
  end
end
