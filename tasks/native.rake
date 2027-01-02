# frozen_string_literal: true

# rubocop:disable Layout/LineLength, Metrics
require "fileutils"
require "rubygems/package"

namespace :native do
  platforms = %w[
    x86_64-linux
    aarch64-linux
    x86_64-darwin
    arm64-darwin
    x64-mingw-ucrt
  ].freeze

  platforms.each do |platform|
    desc "Vendor the #{platform} cdylib and build the #{platform} platform gem"
    task platform do
      build_platform_gem(platform)
    end
  end
end

def native_repo_root
  File.expand_path("..", __dir__)
end

def native_engine_root
  ENV["ETASSIA_ENGINE_DIR"] ||
    File.join(native_repo_root, "tmp", "engine")
end

def native_cdylib(platform)
  require "rb_sys/toolchain_info"

  engine = native_engine_root
  unless File.file?(File.join(engine, "Cargo.toml"))
    abort "engine source not found at #{engine}; run scripts/fetch_engine.rb " \
          "or set ETASSIA_ENGINE_DIR to an etassia-rs checkout"
  end
  triple = RbSys::ToolchainInfo::DATA.fetch(platform).fetch("rust-target")
  target_dir = ENV["CARGO_TARGET_DIR"] || File.join(engine, "target")
  system("cargo", "build", "--release", "-p", "etassia-ffi",
         "--target", triple, chdir: engine) or abort "cargo build failed"
  artifact = Dir[File.join(target_dir, "#{triple}/release/libetassia_ffi.{so,dylib}"),
                 File.join(target_dir, "#{triple}/release/etassia_ffi.dll")].first
  abort "cdylib artifact not found for #{platform} (#{triple})" unless artifact

  artifact
end

def build_platform_gem(platform)
  root = native_repo_root
  artifact = native_cdylib(platform)
  staged_dir = File.join(root, "lib", "etassia", "native")
  staged = File.join(staged_dir, File.basename(artifact))
  FileUtils.mkdir_p(staged_dir)
  FileUtils.cp(artifact, staged)
  previous = ENV.fetch("ETASSIA_VENDOR_CDYLIB", nil)
  ENV["ETASSIA_VENDOR_CDYLIB"] = "1"
  begin
    spec = Gem::Specification.load(File.join(root, "etassia.gemspec"))
    abort "etassia.gemspec failed to load" if spec.nil?

    spec.platform = platform
    gem_file = Gem::Package.build(spec)
    FileUtils.mkdir_p(File.join(root, "pkg"))
    FileUtils.mv(File.join(root, gem_file), File.join(root, "pkg", gem_file))
    puts "Built pkg/#{gem_file}"
  ensure
    ENV["ETASSIA_VENDOR_CDYLIB"] = previous
    FileUtils.rm_f(staged)
  end
end

desc "Build the source gem"
task :gem do
  Dir.chdir(native_repo_root) do
    sh "gem build etassia.gemspec"
  end
end
# rubocop:enable Layout/LineLength, Metrics
