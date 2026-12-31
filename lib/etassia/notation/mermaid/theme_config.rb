# frozen_string_literal: true

require "psych"

module Etassia
  module Notation
    module Mermaid
      # Reads a Mermaid init directive's `theme` setting and maps it onto an
      # Etassia built-in theme name.
      module ThemeConfig
        INIT = /\A%%\{\s*init\s*:\s*(?<payload>.*)\s*\}%%\z/im
        THEMES = {
          "default" => "default",
          "base" => "default",
          "dark" => "dark",
          "light" => "light",
          "high_contrast" => "high_contrast",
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
