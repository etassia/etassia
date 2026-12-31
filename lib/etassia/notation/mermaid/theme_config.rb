# frozen_string_literal: true

require "psych"

module Etassia
  module Notation
    module Mermaid
      # Reads a Mermaid init directive's `theme` setting and maps it onto an
      # Etassia built-in theme name.
      module ThemeConfig
        INIT = /\A%%\{\s*init\s*:\s*(?<payload>.*)\s*\}%%\z/im
        COLOR_MAP = {
          "primaryColor" => :node_fill,
          "mainBkg" => :node_fill,
          "primaryTextColor" => :label_text,
          "textColor" => :label_text,
          "lineColor" => :edge_stroke,
          "primaryBorderColor" => :node_stroke,
          "secondaryColor" => :surface,
          "tertiaryColor" => :surface_variant,
          "background" => :background,
          "titleColor" => :title_text,
          "titleTextColor" => :title_text,
          "nodeBorder" => :node_stroke,
          "edgeLabelBackground" => :background,
          "noteBkgColor" => :note_fill,
          "clusterBkg" => :group_background,
          "clusterBorder" => :border,
        }.freeze
        THEMES = {
          "default" => "default",
          "base" => "default",
          "dark" => "dark",
          "light" => "light",
          "high_contrast" => "high_contrast",
          "neo" => "default",
          "neo-dark" => "dark",
          "classic" => "default",
          "classic-dark" => "dark",
          "neutral" => "default",
          "forest" => "light",
          "redux" => "default",
          "redux-dark" => "dark",
          "redux-neutral" => "light",
          "redux-color" => "default",
          "auto" => "default",
        }.freeze
        private_constant :INIT, :THEMES

        module_function

        def theme(directives)
          Array(directives).reverse_each do |directive|
            value = theme_of(directive)
            return value if value
          end
          nil
        end

        def named(name)
          return nil if name.nil?

          THEMES[name.to_s.downcase]
        end

        def theme_variables(directives)
          Array(directives).reverse_each do |directive|
            values = variables_of(directive)
            return values unless values.empty?
          end
          {}
        end

        def font_family(directives)
          Array(directives).reverse_each do |directive|
            value = font_family_of(directive)
            return value if value
          end
          nil
        end

        def theme_of(directive)
          match = INIT.match(directive)
          return unless match

          config = load_config(match[:payload])
          value = config_theme(config)
          THEMES[value.to_s.downcase] if value
        rescue Psych::Exception
          nil
        end

        def config_theme(config)
          return unless config.is_a?(Hash)

          config["theme"] || config.dig("config", "theme")
        end

        def font_family_of(directive)
          match = INIT.match(directive)
          return unless match

          config = load_config(match[:payload])
          return unless config.is_a?(Hash)

          value = config["fontFamily"] || config.dig("config", "fontFamily")
          text = value.to_s.strip
          text unless text.empty?
        rescue Psych::Exception
          nil
        end

        def variables_of(directive)
          match = INIT.match(directive)
          return {} unless match

          config = load_config(match[:payload])
          variables = config.is_a?(Hash) ? config["themeVariables"] : nil
          variables.is_a?(Hash) ? map_variables(variables) : {}
        rescue Psych::Exception
          {}
        end

        def map_variables(variables)
          variables.each_with_object({}) do |(name, value), out|
            key = COLOR_MAP[name.to_s]
            text = value.to_s.strip
            out[key] = text if key && !text.empty?
          end
        end

        def load_config(payload)
          Psych.safe_load(payload, permitted_classes: [],
                                   permitted_symbols: [], aliases: false)
        end
        private_class_method :theme_of, :font_family_of, :load_config,
                             :config_theme
      end
    end
  end
end
