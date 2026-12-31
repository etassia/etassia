# frozen_string_literal: true

require "lutaml/model"
require_relative "element"

module Etassia
  module Svg
    # SVG Anchor element `<a href="...">`
    #
    # Wraps a rendered node whose Mermaid `click` / `link` statement names an
    # external URL. Children are serialized like Group's.
    class Anchor < Element
      attribute :href, :string
      attribute :title, :string
      attribute :target, :string
      attribute :rel, :string
      attribute :children, Element, collection: true

      writes_attributes :href, :title, :target, :rel

      def initialize(**args)
        super
        self.children ||= []
      end

      def add_child(element)
        children << element
      end

      alias << add_child

      protected

      def xml_lines
        attrs = build_attributes

        return ["<a#{attrs}/>"] if children.empty?

        child_lines = children.flat_map do |child|
          next [] unless child.is_a?(Element)

          child.xml_lines.map { |line| "  #{line}" }
        end
        ["<a#{attrs}>", *child_lines, "</a>"]
      end
    end
  end
end
