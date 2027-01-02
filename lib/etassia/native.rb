# frozen_string_literal: true

# rubocop:disable Layout/LineLength
require "json"
require "rbconfig"
require "ffi"
require_relative "native/version"

module Etassia
  # Renders through the etassia-ffi C ABI (crates/etassia-ffi in etassia-rs).
  #
  # The shared library is looked up in this order:
  #   1. ENV["ETASSIA_NATIVE_LIB"] — exact file path; when set, nothing else is searched.
  #   2. lib/etassia/native/ inside a platform gem (precompiled, no compile at install).
  #   3. target/release, target/debug or tmp/engine/target/release in a checkout.
  # When no library is found, or the Rust core answers `Unported`, rendering
  # falls back to a pure-Ruby callable (default: `Etassia.render`).
  module Native
    LIBRARY_ENV = "ETASSIA_NATIVE_LIB"
    REPO_ROOT = File.expand_path("../..", __dir__)
    PACKAGED_DIR = File.join(__dir__, "native").freeze
    SEARCH_DIRS = [PACKAGED_DIR,
                   File.join(REPO_ROOT, "target", "release"),
                   File.join(REPO_ROOT, "target", "debug"),
                   File.join(REPO_ROOT, "tmp", "engine", "target", "release")].freeze
    LIBRARY_FILENAMES = {
      /darwin/ => "libetassia_ffi.dylib",
      /mswin|mingw/ => "etassia_ffi.dll",
    }.freeze
    private_constant :SEARCH_DIRS, :LIBRARY_FILENAMES

    # The Rust core declined this diagram type; the caller should fall back.
    class Unported < StandardError; end

    # Any other error the native library reports (parse, encoding, ...). Never falls back.
    class RenderError < StandardError
      attr_reader :error_class, :line, :col

      def initialize(error_class, message, line, col)
        @error_class = error_class
        @line = line
        @col = col
        super("#{error_class} at #{line}:#{col}: #{message}")
      end
    end

    # Neither the native library nor the pure-Ruby fallback can render.
    class Unavailable < StandardError; end

    # Loads one cdylib and calls its entry points.
    class Library
      # Matches `struct EtassiaBuf` in crates/etassia-ffi/src/lib.rs (24 bytes on 64-bit).
      class Buf < FFI::Struct
        layout :ptr, :pointer,
               :len, :size_t,
               :status, :int
      end

      attr_reader :path

      def initialize(path, ffi_library: FFI::Library)
        @path = path
        @lib = Module.new do
          extend ffi_library

          ffi_lib path
          attach_function :etassia_render, %i[pointer size_t pointer], Buf.by_value
          attach_function :etassia_render_dim, %i[pointer size_t], Buf.by_value
          attach_function :etassia_detect, %i[pointer size_t], Buf.by_value
          attach_function :etassia_free, [Buf.by_value], :void
        end
        attach_version_functions
      end

      # The version triple JSON reported by the library.
      def version
        raise Unavailable, "the native library does not export etassia_version" unless @has_version

        take(@lib.etassia_version)
      rescue FFI::NotFoundError
        raise Unavailable, "the native library does not export etassia_version"
      end

      def version_triple
        version
      end

      def render(source, options = nil)
        ptr, len = input(source)
        opts_ptr = options && !options.empty? ? FFI::MemoryPointer.from_string(JSON.generate(options)) : nil
        take(@lib.etassia_render(ptr, len, opts_ptr))
      end

      def render_dim(source)
        ptr, len = input(source)
        take(@lib.etassia_render_dim(ptr, len))
      end

      def detect(source)
        ptr, len = input(source)
        take(@lib.etassia_detect(ptr, len))
      end

      private

      def attach_version_functions
        @lib.attach_function(:etassia_version, [], Buf.by_value)
        @lib.attach_function(:etassia_version_triple, [], Buf.by_value)
        @has_version = true
      rescue FFI::NotFoundError
        @has_version = false
      end

      def input(source)
        bytes = source.to_s.encode(Encoding::UTF_8).b
        ptr = FFI::MemoryPointer.new(:uint8, [bytes.bytesize, 1].max)
        ptr.put_bytes(0, bytes)
        [ptr, bytes.bytesize]
      end

      # Copies the buffer out, always frees it, then maps status to result or error.
      def take(buf)
        body = buf[:ptr].read_bytes(buf[:len]).force_encoding(Encoding::UTF_8)
        status = buf[:status]
        @lib.etassia_free(buf)
        return body if status.zero?

        raise_error(body)
      end

      def raise_error(json)
        info = JSON.parse(json)
        raise Unported, info["message"] if info["class"] == "Unported"

        raise RenderError.new(info["class"], info["message"], info["line"], info["col"])
      end
    end

    class << self
      # Pure-Ruby renderer used when the native path cannot answer. Injectable.
      attr_writer :fallback

      def fallback
        @fallback ||= method(:pure_ruby_render)
      end

      # Path of the library that would be loaded, or nil.
      def library_path
        override = ENV.fetch(LIBRARY_ENV, nil)
        return (File.file?(override) ? override : nil) if override && !override.empty?

        SEARCH_DIRS.map { |dir| File.join(dir, library_filename) }.find { |path| File.file?(path) }
      end

      def available?
        !library_path.nil?
      end

      # SVG for `source`. Uses the native library, or the fallback when it is
      # missing or reports Unported. Other native errors raise RenderError.
      def render(source, options: nil, fallback: self.fallback)
        lib = library
        return fallback.call(source) if lib.nil?

        lib.render(source, options)
      rescue Unported
        fallback.call(source)
      end

      # Version triple JSON. Native only; raises Unavailable without the export.
      def version
        lib = library or raise Unavailable,
                               "#{LIBRARY_ENV} is not set and no #{library_filename} was found in the etassia gem"

        lib.version
      end

      def version_triple
        version
      end

      # Diagram type name for `source`. Native only; raises Unavailable without a library.
      def detect(source)
        lib = library or raise Unavailable,
                               "#{LIBRARY_ENV} is not set and no #{library_filename} was found in the etassia gem"

        lib.detect(source)
      end

      # SVG for a DIM document. Native only: DIM has no pure-Ruby
      # implementation, so there is no fallback path; without a library
      # this raises Unavailable.
      def render_dim(source)
        lib = library or raise Unavailable,
                               "#{LIBRARY_ENV} is not set and no #{library_filename} was found in the etassia gem"

        lib.render_dim(source)
      end

      def library
        path = library_path
        return nil if path.nil?

        @libraries ||= {}
        @libraries[path] ||= Library.new(path)
      end

      private

      def library_filename
        host_os = RbConfig::CONFIG["host_os"]
        match = LIBRARY_FILENAMES.find { |pattern, _| pattern.match?(host_os) }
        match ? match.last : "libetassia_ffi.so"
      end

      def pure_ruby_render(source)
        require "etassia"
        Etassia.render(source)
      end
    end
  end
end
# rubocop:enable Layout/LineLength
