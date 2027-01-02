# frozen_string_literal: true

require "date"
require_relative "error"
require_relative "error/pipeline_error"
require_relative "version_triple"

module Etassia
  # Picks the engine behind {Etassia.render}: the Rust runtime bundled in the
  # native library (platform gems or ETASSIA_NATIVE_LIB), or this gem's own
  # Ruby pipeline.
  #
  # `ETASSIA_RUNTIME` selects the mode:
  #
  # - `auto` (default) -- Rust when the native library loads, Ruby otherwise.
  #   Whenever Rust cannot answer (the diagram type is not ported, or it
  #   reports an error) the Ruby pipeline renders the same source, so a
  #   failure is always the Ruby exception, never a native one.
  # - `ruby` -- never touch the native runtime.
  # - `rust` -- require it: a missing library, an unported diagram type or a
  #   native error raises {Engine::PipelineError}. For CI jobs proving
  #   the Rust path.
  #
  # The Rust runtime takes only a source string, so it is used just for a
  # default render (no options) of a source the Mermaid notation handles.
  # Anything else is the Ruby pipeline's job, and the SVG bytes are the same
  # either way.
  module Runtime
    ENV_KEY = "ETASSIA_RUNTIME"
    MODES = %w[auto ruby rust].freeze
    NATIVE_OPTION_KEYS = %i[verbose theme today layout_engine notation
                            metadata].freeze
    BUILTIN_THEMES = %w[default light dark high_contrast].freeze
    NATIVE_NOTATIONS = %i[mermaid plantuml dot].freeze
    private_constant :ENV_KEY, :MODES, :NATIVE_OPTION_KEYS, :BUILTIN_THEMES,
                     :NATIVE_NOTATIONS

    class << self
      # @return [String] the validated mode
      # @raise [ArgumentError] when ETASSIA_RUNTIME names no mode
      def mode
        value = ENV.fetch(ENV_KEY, nil)
        return "auto" if value.nil? || value.empty?
        return value if MODES.include?(value)

        raise ArgumentError,
              "#{ENV_KEY} must be one of #{MODES.join(', ')}, " \
              "got #{value.inspect}"
      end

      # Whether the native library is loadable in this process.
      def native?
        !library.nil?
      end

      # SVG from the Rust runtime, or nil when the caller should render in Ruby.
      #
      # A DIM document has no Ruby renderer at all: it goes to the native
      # engine or refuses with the reason, in every mode.
      #
      # @param source [String]
      # @param options [Hash] Engine#render options; any key rules Rust out
      # @return [String, nil]
      def render(source, options)
        selected = mode
        return nil if selected == "ruby"

        strict = selected == "rust"
        if dim_source?(source, options)
          return dim_render(source)
        end
        if (native_options = native_options(source, options))
          return native_render(source, native_options, strict: strict)
        end

        decline("options or a non-native notation", strict: strict)
      end

      # What {Etassia.render} returns: the native SVG when Rust answers,
      # otherwise the Ruby pipeline's.
      def or_ruby(source, options)
        render(source, options) || Engine.new.render(source, options)
      end

      # The version triple JSON from the native library when it answers,
      # otherwise the Ruby reference triple.
      def version_triple
        native = native_version
        return native if native

        VersionTriple.json
      end

      def native_version
        return if mode == "ruby"

        lib = library
        return if lib.nil?

        lib.version
      rescue ::Etassia::Native::Unavailable, NoMethodError
        nil
      end
      private :native_version

      # Forget the memoised library probe (specs only).
      def reset!
        return unless instance_variable_defined?(:@library)

        remove_instance_variable(:@library)
      end

      private

      def native_render(source, options, strict:)
        lib = library
        if lib.nil?
          return decline("native engine is not available", strict: strict)
        end

        native_call(lib, source, options, strict)
      end

      def native_call(lib, source, options, strict)
        lib.render(source, options)
      rescue ::Etassia::Native::Unported => e
        decline("#{e.message} is not ported", strict: strict)
      rescue ::Etassia::Native::RenderError => e
        decline("it failed: #{e.message}", strict: strict)
      rescue EncodingError
        nil
      rescue ArgumentError
        decline("native engine lacks render options", strict: strict)
      end

      # Nil sends the caller to Ruby; strict mode refuses instead.
      def decline(reason, strict:)
        return nil unless strict

        raise Engine::PipelineError,
              "ETASSIA_RUNTIME=rust cannot render: #{reason}"
      end

      def native_options(source, options)
        return unless source.is_a?(String)
        return unless (options.keys - NATIVE_OPTION_KEYS).empty?

        notation = Notation.resolve(explicit: options[:notation], path: nil,
                                    source: source)
        return unless NATIVE_NOTATIONS.include?(notation.id)

        native_options_for(options)
      end

      def native_options_for(options)
        native = {}
        checks = [
          add_theme_option?(options, native),
          add_layout_option?(options, native),
          add_today_option?(options, native),
          add_verbose_option?(options, native),
          add_metadata_option?(options, native),
        ]
        return unless checks.all?

        notation = options[:notation]
        native[:notation] = notation.to_s if notation
        native
      end

      def add_theme_option?(options, native)
        return true unless options.key?(:theme)

        raw = options[:theme]
        return true if raw.nil?

        name = native_theme_name(raw)
        return false unless name

        native[:theme] = name
        true
      end

      def add_layout_option?(options, native)
        return true unless options.key?(:layout_engine)
        return false unless options[:layout_engine].to_s == "grid"

        native[:layout_engine] = "grid"
        true
      end

      def add_today_option?(options, native)
        today = options[:today]
        return true unless options.key?(:today) && !today.nil?
        return false unless today.is_a?(Date)

        native[:today] = today.iso8601
        true
      end

      def add_verbose_option?(options, native)
        return true unless options.key?(:verbose)

        verbose = options[:verbose]
        return false unless [true, false, nil].include?(verbose)

        native[:verbose] = verbose unless verbose.nil?
        true
      end

      def add_metadata_option?(options, native)
        return true unless options.key?(:metadata)

        return false unless [true, false, nil].include?(options[:metadata])

        native[:metadata] = options[:metadata] unless options[:metadata].nil?
        true
      end

      def native_theme_name(theme)
        return if theme.nil?
        return unless theme.is_a?(String) || theme.is_a?(Symbol)

        name = theme.to_s
        name if BUILTIN_THEMES.include?(name)
      end

      def dim_source?(source, options)
        return false unless options.empty? && source.is_a?(String)

        notation = Notation.resolve(explicit: nil, path: nil, source: source)
        notation.id == :dim
      end

      # DIM renders native-only; without the gem there is no fallback to
      # decline into, so both modes refuse with the same clear reason.
      def dim_render(source)
        lib = library
        return lib.render_dim(source) unless lib.nil?

        raise Engine::PipelineError,
              "rendering a DIM document requires the native engine " \
              "(install a platform build of the etassia gem or set #{::Etassia::Native::LIBRARY_ENV})"
      end

      # The Native::Library, or nil. Probed once: `require` of an absent gem
      # means "use Ruby".
      def library
        return @library if instance_variable_defined?(:@library)

        @library = probe
      end

      def probe
        require "etassia/native"
        ::Etassia::Native.library
      rescue LoadError
        nil
      end
    end
  end
end
