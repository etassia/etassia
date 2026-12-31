# frozen_string_literal: true

# rubocop:disable Layout/LineLength, Metrics, Style/RescueModifier

require "digest"
require "json"
require "fileutils"

# Renders diagram sources for the etassia-render GitHub Action and emits a
# manifest carrying source/SVG hashes and the version triple.
module GithubActionRender
  module_function

  def run(patterns:, check:, manifest_path:)
    require "etassia"
    require "etassia/notation/plantuml"
    files = expand(patterns)
    results = files.map { |path| render_one(path, check) }
    write_manifest(manifest_path, results)
    report(results, check)
    results.all? { |row| row[:status] != :diff } || !check
  end

  def expand(patterns)
    list = patterns.to_s.split(",").map(&:strip).reject(&:empty?)
    list = ["**/*.mmd"] if list.empty?
    list.flat_map { |pattern| Dir.glob(pattern, File::FNM_EXTGLOB) }
      .sort.uniq.select { |path| File.file?(path) }
  end

  def render_one(path, check)
    source = File.binread(path)
    svg = Etassia.render(source).b
    target = output_path(path)
    status = write_output(target, svg, check)
    {
      source: path, svg: target,
      source_sha256: Digest::SHA256.hexdigest(source),
      svg_sha256: Digest::SHA256.hexdigest(svg),
      status: status
    }
  end

  def output_path(path)
    ext = File.extname(path)
    ext.empty? ? "#{path}.svg" : "#{path.delete_suffix(ext)}.svg"
  end

  def write_output(target, svg, check)
    if check
      return File.binread(target) == svg ? :ok : :diff if File.file?(target)

      return :diff
    end
    FileUtils.mkdir_p(File.dirname(target))
    File.binwrite(target, svg)
    :written
  end

  def write_manifest(path, results)
    triple = JSON.parse(Etassia::Runtime.version_triple) rescue nil
    manifest = {
      "version" => Etassia::VERSION,
      "version_triple" => triple,
      "files" => results.map { |row| row.except(:status) },
    }
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, "#{JSON.pretty_generate(manifest)}\n")
  end

  def report(results, check)
    results.each do |row|
      puts "#{row[:status]} #{row[:source]} -> #{row[:svg]}"
    end
    return unless check && results.any? { |row| row[:status] == :diff }

    warn "etassia: byte-check failed for #{results.count { |r| r[:status] == :diff }} file(s)"
  end
end

if __FILE__ == $PROGRAM_NAME
  ok = GithubActionRender.run(
    patterns: ENV.fetch("ETASSIA_ACTION_FILES", "**/*.mmd"),
    check: ENV.fetch("ETASSIA_ACTION_CHECK", "false") == "true",
    manifest_path: ENV.fetch("ETASSIA_ACTION_MANIFEST", "etassia-manifest.json"),
  )
  exit(ok ? 0 : 1)
end
# rubocop:enable Layout/LineLength, Metrics, Style/RescueModifier
