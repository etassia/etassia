# frozen_string_literal: true

module Etassia
  module Notation
    # What a notation's `parse` hands to the engine: the detected type, the
    # parsed diagram model, and the classes that lay it out and draw it.
    class Parsed
      attr_reader :type, :diagram, :transform, :renderer, :layout_engine,
                  :name, :theme, :font_family, :theme_variables,
                  :accessibility_source

      def initialize(type:, diagram:, transform:, renderer:,
                     layout_engine: nil)
        @type = type
        @diagram = diagram
        @transform = transform
        @renderer = renderer
        @layout_engine = layout_engine
        @theme = nil
        @font_family = nil
        @theme_variables = {}
        @accessibility_source = nil
        freeze
      end

      # @param name [String, nil] what the source's opener named the
      #   diagram (PlantUML's `@startuml foo`); untrusted text that never
      #   changes the drawing
      # @return [Parsed] a copy of this result carrying `name`
      def with_theme(theme)
        copy = clone(freeze: false)
        copy.instance_variable_set(:@theme, theme)
        copy.freeze
      end

      def with_font_family(font_family)
        copy = clone(freeze: false)
        copy.instance_variable_set(:@font_family, font_family)
        copy.freeze
      end

      def with_theme_variables(theme_variables)
        copy = clone(freeze: false)
        copy.instance_variable_set(:@theme_variables, theme_variables)
        copy.freeze
      end

      def with_name(name)
        copy = clone(freeze: false)
        copy.instance_variable_set(:@name, name)
        copy.freeze
      end

      # @param source [String] the intermediate Mermaid source a translating
      #   notation produced; accessibility statements in it describe the result
      # @return [Parsed] a copy of this result carrying `source`
      def with_accessibility_source(source)
        copy = clone(freeze: false)
        copy.instance_variable_set(:@accessibility_source, source)
        copy.freeze
      end
    end
  end
end
