# frozen_string_literal: true

require_relative "etassia/version"
require_relative "etassia/error"
require_relative "etassia/error_report"
require_relative "etassia/runtime"
require_relative "etassia/notation/builtin"

module Etassia
  # Faults a hostile DOCUMENT can provoke that are not `StandardError`, so
  # every ordinary rescue in this gem -- and in any host embedding it --
  # lets them past and the process goes down. Exactly these two are exhaustion
  # caused by the source being rendered; the rest are Ruby's own control flow
  # (`SystemExit`, `SignalException`, `Timeout::ExitException`, `fatal`), a
  # broken install (`ScriptError`), or `SecurityError`. Those MUST reach the
  # caller or `exit`, Ctrl-C and `Timeout.timeout` stop working. See
  # `spec/etassia/engine_exhaustion_errors_spec.rb` for the two-way machine
  # check of this allowlist; adding a class is a human decision, taken here.
  EXHAUSTION_ERRORS = [SystemStackError, NoMemoryError].freeze

  # Convenience method for rendering diagrams to SVG
  #
  # @param source [String] diagram source code
  # @param options [Hash] Rendering options, see {Engine#render}
  # @return [String] SVG output
  # @see Runtime for the optional Rust runtime (ETASSIA_RUNTIME)
  def self.render(source, options = {}) = Runtime.or_ruby(source, options)
  autoload :Dim, "etassia/dim"
  autoload :DimExport, "etassia/dim_export"
  autoload :Metadata, "etassia/metadata"
  autoload :VersionTriple, "etassia/version_triple"

  # The DIM SPEC §4 version triple for the Ruby reference runtime.
  def self.version_triple(runtime: "ruby", renderer_version: Etassia::VERSION)
    VersionTriple.to_h(runtime: runtime, renderer_version: renderer_version)
  end
end
