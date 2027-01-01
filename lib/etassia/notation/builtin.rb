# frozen_string_literal: true

# Internal manifest: loads every built-in component of the Mermaid
# diagram types in Notation::Mermaid::TYPES. Not public API; its contents
# may change in any release.

# Load lutaml's diagnostics profile under UTF-8 before theme loading
# triggers lutaml transforms (see lutaml_diagnostics.rb).
require_relative "../lutaml_diagnostics"

# Load modules in dependency order
require_relative "../js_number"
require_relative "../source"
require_relative "../text_measurement"
require_relative "../layout/grid"
require_relative "../diagram_registry"
require_relative "mermaid"
require_relative "../theme"
require_relative "../theme/registry"
require_relative "../svg"
require_relative "../parser"
require_relative "../diagram"
require_relative "../layout"
require_relative "../renderer"
require_relative "../notation"
require_relative "../engine"

# Initialize theme registry with built-in themes
Etassia::Theme::Registry.load_builtin_themes

# Parser, layout and renderer files are named after the type's class
# (`XyChart` -> `xy_chart.rb`); the lookups in Parser.for and friends find
# the classes these files define.
layers = %w[parser layout renderer]
Etassia::Notation::Mermaid::TYPES.each do |type, row|
  name = row[:name] || type.to_s.split("_").map(&:capitalize).join
  file = name.gsub(/([a-z\d])([A-Z])/, '\\1_\\2').downcase
  layers.each { |layer| require_relative "../#{layer}/#{file}" }
end

require_relative "dot"
Etassia::Notation.register(Etassia::Notation::Mermaid)
require_relative "plantuml_salt"
require_relative "plantuml_data"
require_relative "dim"
Etassia::Notation.register(Etassia::Notation::Dim)
require_relative "structurizr"
require_relative "d2"
