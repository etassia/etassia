# frozen_string_literal: true

require_relative "lib/etassia/version"

Gem::Specification.new do |spec|
  spec.name          = "etassia"
  spec.version       = Etassia::VERSION
  spec.authors       = ["Ribose Inc."]
  spec.email         = ["open.source@ribose.com"]

  spec.summary       = "Mermaid diagram renderer with SVG output and " \
                       "optional native engine"
  spec.description   = "Etassia is a Mermaid diagram rendering engine. It " \
                       "parses Mermaid syntax and generates deterministic " \
                       "SVG output with a Ruby reference pipeline; platform " \
                       "builds of this gem also bundle the Rust native " \
                       "engine. Supports 24 diagram types: flowcharts, " \
                       "sequence, class, state, ER, C4, block, architecture, " \
                       "Gantt, timeline, Git graph, mindmap, Kanban, " \
                       "user journey, pie, quadrant, radar, XY charts, " \
                       "requirement, Sankey, packet, treemap, info, and " \
                       "error displays."
  spec.homepage      = "https://github.com/claricle/etassia"
  spec.license       = "BSD-2-Clause"
  spec.required_ruby_version = ">= 3.3.0"

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["bug_tracker_uri"] = "#{spec.homepage}/issues"
  spec.metadata["rubygems_mfa_required"] = "true"

  spec.files = Dir.chdir(File.expand_path(__dir__)) do
    (Dir["{lib,exe}/**/*"] + Dir["README.adoc"] +
      Dir["LICENSE*"] + Dir["CHANGELOG*"])
      .select { |f| File.file?(f) }
  end
  # Binaries are never tracked in git. Platform gems vendor the etassia-ffi
  # cdylib through the native:<platform> tasks; a plain `gem build` stays
  # binary-free and uses the Ruby reference pipeline.
  spec.files.reject! do |f|
    next false unless %w[.dll .so .dylib].any? { |ext| f.end_with?(ext) }

    vendored = ENV.fetch("ETASSIA_VENDOR_CDYLIB", nil) == "1"
    native_dir = f.start_with?("lib/etassia/native/")
    names = %w[libetassia_ffi.so libetassia_ffi.dylib etassia_ffi.dll]
    !(vendored && native_dir && names.include?(File.basename(f)))
  end
  spec.bindir        = "exe"
  spec.executables   = spec.files.grep(%r{^exe/}) { |f| File.basename(f) }
  spec.require_paths = ["lib"]

  # Optional ELK placement (layout_engine: :elk) for layouts implementing
  # placement=/source_placement=; grid remains the default for every type.
  spec.add_dependency "elkrb", "~> 2.0", ">= 2.0.1"
  spec.add_dependency "ffi", "~> 1.16"
  spec.add_dependency "kramdown", "~> 2.5"
  # From 0.8.32, a `collection: true` attribute reads back as an Array even
  # after a scalar assignment; read it through Array(...), never raw.
  spec.add_dependency "logger"
  spec.add_dependency "lutaml", "~> 0.12"
  spec.add_dependency "moxml", "~> 0.7"
  spec.add_dependency "plurimath-parslet", "~> 3.0"
  spec.add_dependency "thor"
end
