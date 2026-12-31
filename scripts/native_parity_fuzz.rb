#!/usr/bin/env ruby
# frozen_string_literal: true

# Native-run parity fuzz: generates random Mermaid sources with the same
# seeded generators the mermaid-js differential fuzzers use and checks the
# Rust runtime (the etassia-native binding over the C ABI) against the Ruby
# reference. The same source must render to the same SVG bytes through
# both, and where the Ruby grammar rejects a source the Rust parser must
# reject it too; any other outcome is a divergence, reported with the
# generated source (a single-statement diagram, already minimal).
#
# Tooling only, like the other *_fuzz.rb scripts: it does not ship in the
# gem and is not exercised by `rake`/`rspec`. Run by the scheduled `fuzz`
# workflow (`.github/workflows/fuzz.yml`), or locally with the native
# library built:
#
#   ruby scripts/native_parity_fuzz.rb [--seed N] [--count N] [--verbose]
#
# Requires the native library to be reachable through ETASSIA_NATIVE_LIB
# (and RUBYLIB pointing at the etassia-rs Ruby binding), the same setup
# the native-runtime CI job uses.
#
# Exit status: 0 if Ruby and Rust agreed on every case, 1 if any case
# diverged, 2 if the native library could not be loaded.

require "bundler/setup"
require "optparse"

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))

require "etassia"
require_relative "mermaid_fuzz"
require_relative "flowchart_fuzz"
require_relative "class_diagram_fuzz"
require_relative "state_diagram_fuzz"
require_relative "er_diagram_fuzz"
require_relative "sequence_fuzz"

begin
  require "etassia/native"
rescue LoadError => e
  abort "etassia-native is not loadable (set ETASSIA_NATIVE_LIB and " \
        "RUBYLIB): #{e.message}"
end

# The parity check and its CLI. Comparison helpers are module functions so
# the runner stays thin; outcomes are [status, value] pairs where status is
# :ok (value is SVG), :reject (value is an error class), :unported (value
# is the native message) or :crash (value is the exception text).
module NativeParityFuzz
  # Types whose harnesses share MermaidFuzz::IdentifierGenerator.
  SHARED_GENERATOR_TYPES = {
    "flowchart" => FlowchartFuzz,
    "class_diagram" => ClassDiagramFuzz,
    "state_diagram" => StateDiagramFuzz,
    "er_diagram" => ErDiagramFuzz,
  }.freeze

  # Per-type sources: the type's fixed known-divergence corpus plus `count`
  # random cases from its seeded generator. Sequence has its own generator.
  def self.cases_for(rng, count)
    types = SHARED_GENERATOR_TYPES.to_h do |name, mod|
      generator = mod::RUNNER_KWARGS[:generator_factory].call(rng)
      [name, mod::KNOWN_DIVERGENCES + generator.cases(count)]
    end
    sequence = SequenceFuzz::Generator.new(rng).cases(count)
    types.merge("sequence" => SequenceFuzz::KNOWN_DIVERGENCES + sequence)
  end

  def self.ruby_outcome(source)
    ENV["ETASSIA_RUNTIME"] = "ruby"
    [:ok, Etassia.render(source)]
  rescue Etassia::Error => e
    [:reject, e.class.name]
  rescue StandardError => e
    [:crash, "#{e.class}: #{e.message}"]
  end

  def self.native_outcome(library, source)
    [:ok, library.render(source)]
  rescue Etassia::Native::Unported => e
    [:unported, e.message]
  rescue Etassia::Native::RenderError => e
    [:reject, e.error_class]
  rescue StandardError => e
    [:crash, "#{e.class}: #{e.message}"]
  end

  # [status, detail]: :agree (both sides produced the same outcome),
  # :fallback (the native engine declined a source Ruby renders — the
  # documented Unported fallback signal, not a divergence), or :diverge
  # (detail is a sentence describing the divergence). Where the Ruby
  # grammar rejects a source, a native rejection is agreement: the
  # runtime falls back to the Ruby error, so the Rust error class need
  # not match.
  def self.compare(ruby, native)
    return crash_report(ruby, native) if crash?(ruby)
    return crash_report(ruby, native) if crash?(native)

    compare_outcomes(ruby, native)
  end

  def self.compare_outcomes(ruby, native)
    rk, rv = ruby
    nk, nv = native
    return [:fallback, nv.to_s] if fallback?(rk, nk)
    return bytes_compare(rv, nv) if rk == :ok && nk == :ok
    return [:agree, nil] if rejected_both?(rk, nk)

    divergence(rk, rv, nv)
  end

  def self.fallback?(ruby_status, native_status)
    ruby_status == :ok && native_status == :unported
  end

  def self.rejected_both?(ruby_status, native_status)
    ruby_status != :ok && native_status != :ok
  end

  def self.divergence(ruby_status, ruby_value, native_value)
    if ruby_status == :ok
      [:diverge, "native rejected but Ruby rendered " \
                 "#{ruby_value.bytesize} bytes"]
    else
      [:diverge, "native rendered #{native_value.bytesize} bytes but Ruby " \
                 "rejected (#{ruby_value})"]
    end
  end

  def self.crash?(outcome)
    outcome[0] == :crash
  end

  def self.crash_report(ruby, native)
    detail = if crash?(native)
               "native crashed: #{native[1]}"
             else
               "ruby crashed: #{ruby[1]}"
             end
    [:diverge, detail]
  end

  def self.bytes_compare(ruby_svg, native_svg)
    return [:agree, nil] if ruby_svg.b == native_svg.b

    [:diverge, "SVG bytes differ (#{ruby_svg.bytesize} vs " \
               "#{native_svg.bytesize} bytes)"]
  end

  # Parses CLI options, runs the comparison per case and prints the report.
  class CLI
    def self.run(argv)
      new(argv).run
    end

    def initialize(argv)
      @seed = nil
      @count = 100
      @verbose = false
      parse!(argv)
    end

    def run
      library = Etassia::Native.library
      if library.nil?
        abort("the native library is not reachable (ETASSIA_NATIVE_LIB)")
      end

      seed = @seed || Random.new_seed
      puts "seed=#{seed}"
      counts = campaign(library, seed)
      puts summary(counts)
      exit(counts[:diverge].zero? ? 0 : 1)
    end

    private

    def campaign(library, seed)
      counts = { total: 0, agree: 0, fallback: 0, diverge: 0 }
      types = NativeParityFuzz.cases_for(Random.new(seed), @count)
      types.each do |name, cases|
        cases.each { |kase| tally(counts, name, kase, library) }
      end
      counts
    end

    def tally(counts, name, kase, library)
      counts[:total] += 1
      status, detail = check(library, kase)
      counts[status] += 1 unless status == :agree
      announce(name, kase, status, detail)
    end

    def announce(name, kase, status, detail)
      return unless status == :diverge || @verbose

      label = status == :diverge ? "DIVERGENCE" : status.to_s
      line = "#{label} [#{name}] #{kase.id}: #{kase.source.inspect}"
      line += " -- #{detail}" if detail
      puts line
    end

    def summary(counts)
      "#{counts[:total]} cases, #{counts[:fallback]} native fallbacks, " \
        "#{counts[:diverge]} divergences"
    end

    def check(library, kase)
      ruby = NativeParityFuzz.ruby_outcome(kase.source)
      native = NativeParityFuzz.native_outcome(library, kase.source)
      NativeParityFuzz.compare(ruby, native)
    end

    def parse!(argv)
      OptionParser.new do |o|
        o.banner = "Usage: ruby scripts/native_parity_fuzz.rb " \
                   "[--seed N] [--count N] [--verbose]"
        o.on("--seed N", Integer) { |v| @seed = v }
        o.on("--count N", Integer) { |v| @count = v }
        o.on("--verbose") { @verbose = true }
      end.parse!(argv)
    end
  end
end

NativeParityFuzz::CLI.run(ARGV) if $PROGRAM_NAME == __FILE__
