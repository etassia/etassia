# frozen_string_literal: true

require_relative "etassia/version"
require_relative "etassia/error"
require_relative "etassia/error_report"
require_relative "etassia/runtime"
require_relative "etassia/notation/builtin"

module Etassia
  # Faults a hostile DOCUMENT can provoke that are not `StandardError`, so
  # every ordinary rescue in this gem -- and in any host embedding it --
  # lets them past and the process goes down.
  # Derived rather than collected a name at a time: every `Exception`
  # descendant loaded in this process that is not a `StandardError` was
  # enumerated and classified, and exactly these two are exhaustion caused
  # by the source being rendered. The rest are Ruby's own control flow
  # (`SystemExit`, `SignalException`, `Timeout::ExitException`, `fatal`),
  # a broken install (`ScriptError` and its subclasses), or `SecurityError`
  # -- none of which mean "this diagram failed to render", and three of
  # which MUST reach the caller or `exit`, Ctrl-C and a host's
  # `Timeout.timeout` stop working. That is why this is an allowlist of two
  # and not a `rescue Exception` with a list of exemptions.
  #
  # `spec/etassia/engine_exhaustion_errors_spec.rb` lists the loaded hierarchy
  # and holds this list against it in the two directions a machine can
  # decide: every name here really is outside `StandardError`, and no
  # control-flow class is here. Whether a NEW class is exhaustion is a
  # judgement Ruby exposes no marker for, so no spec can make that call --
  # adding one to this list is a human decision, taken here.
  EXHAUSTION_ERRORS = [SystemStackError, NoMemoryError].freeze

  # Convenience method for rendering diagrams to SVG
  #
  # @param source [String] diagram source code
  # @param options [Hash] Rendering options, see {Engine#render}
  # @return [String] SVG output
  # @see Runtime for the optional Rust runtime (ETASSIA_RUNTIME)
  def self.render(source, options = {}) = Runtime.or_ruby(source, options)
  autoload :Dim, "etassia/dim"
  autoload :VersionTriple, "etassia/version_triple"

  # The DIM SPEC §4 version triple for the Ruby reference runtime.
  def self.version_triple(runtime: "ruby", renderer_version: Etassia::VERSION)
    VersionTriple.to_h(runtime: runtime, renderer_version: renderer_version)
  end
end
