# frozen_string_literal: true

# rubocop:disable Layout/LineLength, Metrics, RSpec/ExampleLength, RSpec/MultipleExpectations
require "spec_helper"
require "fileutils"
require "tmpdir"
require "etassia/native"

module NativeSpecFakeFFI
  class << self
    attr_accessor :handlers
  end

  def self.reset!
    self.handlers = {}
  end

  def ffi_lib(path)
    @ffi_path = path
  end

  def attach_function(name, _args, _return_type)
    handler = NativeSpecFakeFFI.handlers.fetch(name) do
      raise FFI::NotFoundError,
            "Function '#{name}' not found in library"
    end
    define_singleton_method(name) do |*args|
      handler.call(*args)
    end
  end
end

RSpec.describe Etassia::Native do
  let(:buf_class) { Etassia::Native::Library::Buf }

  def make_buf(body, status: 0)
    ptr = FFI::MemoryPointer.new(:uint8, [body.bytesize, 1].max)
    ptr.put_bytes(0, body) unless body.empty?
    buf = buf_class.new
    buf[:ptr] = ptr
    buf[:len] = body.bytesize
    buf[:status] = status
    buf
  end

  def fake_library(handlers = {})
    NativeSpecFakeFFI.reset!
    all_defaults = {
      etassia_render: ->(*_args) { make_buf("<svg>native</svg>") },
      etassia_render_dim: ->(*_args) { make_buf("<svg>dim</svg>") },
      etassia_detect: ->(*_args) { make_buf("pie") },
      etassia_free: ->(_buf) {},
      etassia_version: -> { make_buf('{"renderer":"etassia"}') },
      etassia_version_triple: -> { make_buf('{"renderer":"etassia"}') },
    }
    NativeSpecFakeFFI.handlers = all_defaults.merge(handlers)
    Etassia::Native::Library.new("/fake/libetassia_ffi",
                                 ffi_library: NativeSpecFakeFFI)
  end

  after do
    ENV.delete(described_class::LIBRARY_ENV)
    described_class.fallback = nil
    if described_class.instance_variable_defined?(:@libraries)
      described_class.remove_instance_variable(:@libraries)
    end
  end

  describe "Library" do
    it "renders with and without options" do
      lib = fake_library

      expect(lib.render("pie")).to eq("<svg>native</svg>")
      expect(lib.render("pie", theme: "dark")).to eq("<svg>native</svg>")
    end

    it "renders a DIM document and detects a diagram type" do
      lib = fake_library

      expect(lib.render_dim("{}")).to eq("<svg>dim</svg>")
      expect(lib.detect("pie")).to eq("pie")
    end

    it "reports the version triple" do
      lib = fake_library

      expect(lib.version).to include('"renderer":"etassia"')
      expect(lib.version_triple).to eq(lib.version)
    end

    it "raises Unavailable when the library lacks version exports" do
      handlers = {
        etassia_render: ->(*_args) { make_buf("<svg/>") },
        etassia_render_dim: ->(*_args) { make_buf("<svg/>") },
        etassia_detect: ->(*_args) { make_buf("pie") },
        etassia_free: ->(_buf) {},
      }
      NativeSpecFakeFFI.reset!
      NativeSpecFakeFFI.handlers = handlers
      lib = Etassia::Native::Library.new("/fake/lib",
                                         ffi_library: NativeSpecFakeFFI)

      expect { lib.version }.to raise_error(described_class::Unavailable)
    end

    it "raises Unavailable when the version symbol is missing at call time" do
      lib = fake_library(
        etassia_version: -> { raise FFI::NotFoundError, "etassia_version" },
      )

      expect { lib.version }.to raise_error(described_class::Unavailable)
    end

    it "raises Unported for a declined diagram" do
      lib = fake_library(
        etassia_render: lambda do |*_args|
          make_buf('{"class":"Unported","message":"sankey","line":0,"col":0}',
                   status: 1)
        end,
      )

      expect { lib.render("sankey") }
        .to raise_error(described_class::Unported, "sankey")
    end

    it "raises RenderError for a native error" do
      lib = fake_library(
        etassia_detect: lambda do |*_args|
          make_buf('{"class":"DiagramTypeError","message":"none","line":1,"col":2}',
                   status: 1)
        end,
      )

      expect { lib.detect("") }.to raise_error(described_class::RenderError) do |error|
        expect(error.error_class).to eq("DiagramTypeError")
        expect(error.line).to eq(1)
        expect(error.col).to eq(2)
      end
    end
  end

  describe ".library_path" do
    it "honours an existing ETASSIA_NATIVE_LIB override" do
      Dir.mktmpdir do |dir|
        path = File.join(dir, "libetassia_ffi.so")
        File.write(path, "")
        ENV[described_class::LIBRARY_ENV] = path

        expect(described_class.library_path).to eq(path)
        expect(described_class).to be_available
      end
    end

    it "returns nil when the override points nowhere" do
      ENV[described_class::LIBRARY_ENV] = "/nonexistent/libetassia_ffi.so"

      expect(described_class.library_path).to be_nil
      expect(described_class).not_to be_available
    end

    it "searches packaged locations when no override is set" do
      ENV.delete(described_class::LIBRARY_ENV)
      Dir.mktmpdir do |dir|
        expected = File.join(dir, described_class.send(:library_filename))
        File.write(expected, "")
        stub_const("Etassia::Native::SEARCH_DIRS", [dir])

        expect(described_class.library_path).to eq(expected)
      end
    end

    it "uses platform-specific filenames for darwin, windows and linux" do
      ENV.delete(described_class::LIBRARY_ENV)
      original = RbConfig::CONFIG["host_os"]
      begin
        { "darwin23" => "libetassia_ffi.dylib",
          "mingw32" => "etassia_ffi.dll",
          "mswin32" => "etassia_ffi.dll",
          "linux-gnu" => "libetassia_ffi.so" }.each do |host, filename|
          RbConfig::CONFIG["host_os"] = host
          dir = Dir.mktmpdir
          expected = File.join(dir, filename)
          File.write(expected, "")
          stub_const("Etassia::Native::SEARCH_DIRS", [dir])
          expect(described_class.library_path).to eq(expected)
          FileUtils.rm_rf(dir)
        end
      ensure
        RbConfig::CONFIG["host_os"] = original
      end
    end
  end

  describe ".library" do
    it "returns nil when no library is found" do
      ENV[described_class::LIBRARY_ENV] = "/nonexistent/lib.so"

      expect(described_class.library).to be_nil
    end

    it "memoizes the loaded Library per path" do
      Dir.mktmpdir do |dir|
        path = File.join(dir, "libetassia_ffi.so")
        File.write(path, "")
        ENV[described_class::LIBRARY_ENV] = path
        lib = fake_library
        allow(described_class::Library).to receive(:new).and_return(lib)

        expect(described_class.library).to equal(lib)
        expect(described_class.library).to equal(lib)
        expect(described_class::Library).to have_received(:new).once
      end
    end
  end

  describe ".render" do
    it "uses a fallback when no library is available" do
      ENV[described_class::LIBRARY_ENV] = "/nonexistent/lib.so"
      fallback = ->(source) { "fallback:#{source}" }

      expect(described_class.render("pie", fallback: fallback)).to eq("fallback:pie")
    end

    it "uses the library when available" do
      lib = fake_library
      allow(described_class).to receive(:library).and_return(lib)

      expect(described_class.render("pie")).to eq("<svg>native</svg>")
    end

    it "falls back when the library reports Unported" do
      lib = fake_library(
        etassia_render: lambda do |*_args|
          make_buf('{"class":"Unported","message":"pie","line":0,"col":0}',
                   status: 1)
        end,
      )
      allow(described_class).to receive(:library).and_return(lib)
      fallback = ->(source) { "fallback:#{source}" }

      expect(described_class.render("pie", fallback: fallback)).to eq("fallback:pie")
    end

    it "uses the default pure-Ruby fallback when no library is available" do
      ENV[described_class::LIBRARY_ENV] = "/nonexistent/lib.so"
      allow(Etassia).to receive(:render).and_return("<svg>ruby</svg>")

      expect(described_class.render("pie")).to eq("<svg>ruby</svg>")
      expect(Etassia).to have_received(:render).with("pie")
    end

    it "allows injecting the fallback callable" do
      described_class.fallback = ->(_source) { "<svg>injected</svg>" }

      expect(described_class.fallback.call("pie")).to eq("<svg>injected</svg>")
    end
  end

  describe ".version, .version_triple, .detect and .render_dim" do
    it "delegates to the library when present" do
      lib = fake_library
      allow(described_class).to receive(:library).and_return(lib)

      expect(described_class.version).to include('"renderer":"etassia"')
      expect(described_class.version_triple).to eq(described_class.version)
      expect(described_class.detect("pie")).to eq("pie")
      expect(described_class.render_dim("{}")).to eq("<svg>dim</svg>")
    end

    it "raises Unavailable without a library" do
      ENV[described_class::LIBRARY_ENV] = "/nonexistent/lib.so"

      expect { described_class.version }.to raise_error(described_class::Unavailable)
      expect { described_class.version_triple }.to raise_error(described_class::Unavailable)
      expect { described_class.detect("pie") }.to raise_error(described_class::Unavailable)
      expect { described_class.render_dim("{}") }
        .to raise_error(described_class::Unavailable)
    end
  end

  describe "version" do
    it "follows the gem version" do
      expect(described_class::VERSION).to eq(Etassia::VERSION)
    end
  end
end
# rubocop:enable Layout/LineLength, Metrics, RSpec/ExampleLength, RSpec/MultipleExpectations
