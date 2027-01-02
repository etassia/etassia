# frozen_string_literal: true

# rubocop:disable Layout/LineLength, RSpec/ExampleLength, RSpec/LetBeforeExamples, RSpec/ScatteredLet, Style/TrailingCommaInHashLiteral
require "spec_helper"
require "rake"
require "open3"
require "rbconfig"
require "tmpdir"
require "fileutils"

# spec_helper.rb already requires "etassia" process-wide, so an in-process load
# of tasks/benchmark.rake cannot reproduce the NoMethodError guarded here.
# Shell out to a fresh `ruby` process instead, loading only what the real
# Rakefile loads before `tasks/*.rake` (a bare Etassia module via
# lib/etassia/version.rb).
module BareEtassiaModuleHelper
  def run_against_bare_etassia_module(repo_root, ruby_after_load)
    script = <<~RUBY
      require 'rake'
      require_relative 'lib/etassia/version'
      load 'tasks/benchmark.rake'
      #{ruby_after_load}
    RUBY
    Open3.capture3("ruby", "-I", "lib", "-e", script, chdir: repo_root)
  end
end

RSpec.describe Rake::DSL, :aggregate_failures do
  include BareEtassiaModuleHelper

  let(:repo_root) { File.expand_path("../..", __dir__) }

  it "lets PerformanceBenchmarker call Etassia.render after only the " \
     "gemspec-style load (regression for the NoMethodError)" do
    _out, err, status = run_against_bare_etassia_module(
      repo_root, "puts Etassia.render(\"graph TD\\nA-->B\").class"
    )

    expect(status).to be_success, "expected success, got:\n#{err}"
    expect(err).not_to include("NoMethodError")
  end

  context "with the Etassia require removed" do
    let(:source) { File.read(File.join(repo_root, "tasks/benchmark.rake")) }
    let(:without_require) { source.sub("require \"etassia\"\n", "") }
    let(:mutation_result) do
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, "tasks"))
        File.write(File.join(dir, "tasks/benchmark.rake"), without_require)
        FileUtils.ln_s(File.join(repo_root, "lib"), File.join(dir, "lib"))
        run_against_bare_etassia_module(dir,
                                        'Etassia.render("graph TD\\nA-->B")')
      end
    end

    it "actually removes the require from the source" do
      expect(without_require).not_to eq(source)
    end

    it "fails the same way as the original load-order bug" do
      _out, err, status = mutation_result
      expect(status).not_to be_success
      expect(err).to include("NoMethodError")
    end
  end

  describe "benchmark helpers" do
    subject(:benchmarker) { PerformanceBenchmarker.new(iterations: 3, startup_runs: 1) }

    around do |example|
      original_application = Rake.application
      Rake.application = Rake::Application.new
      load File.expand_path("../../tasks/benchmark.rake", __dir__)
      example.run
    ensure
      Rake.application = original_application
    end

    it "labels a ratio at or above 1 as faster, using the ratio directly" do
      expect(benchmarker.send(:speedup_label, 2.0)).to eq("2.0x faster")
      expect(benchmarker.send(:speedup_label, 1.0)).to eq("1.0x faster")
    end

    it "labels a ratio below 1 as slower, using the inverted ratio " \
       "(not the raw fraction)" do
      expect(benchmarker.send(:speedup_label, 0.5)).to eq("2.0x slower")
      expect(benchmarker.send(:speedup_label, 0.25)).to eq("4.0x slower")
    end

    it "reports median and p95 from warm samples" do
      stats = benchmarker.send(:stats_for, [0.004, 0.001, 0.003, 0.002])
      expect(stats[:count]).to eq(4)
      expect(stats[:median]).to eq(0.0025)
      expect(stats[:p95]).to eq(0.004)
    end

    it "parses macOS maximum resident set size in bytes" do
      output = "   123456  maximum resident set size\n   9999  peak memory footprint\n"
      expect(benchmarker.send(:parse_peak_rss, output)).to eq(123_456)
    end

    it "parses Linux maximum resident set size in kilobytes" do
      output = "\tMaximum resident set size (kbytes): 512\n"
      expect(benchmarker.send(:parse_peak_rss, output)).to eq(524_288)
    end

    it "returns nil when no RSS line is present" do
      expect(benchmarker.send(:parse_peak_rss, "no time output")).to be_nil
    end

    it "reports a plain note when peak RSS could not be measured" do
      stub = Class.new(PerformanceBenchmarker) do
        def mermaid_available? = false
        def measure_peak_rss(_command) = nil
      end.new(iterations: 1, startup_runs: 1)
      expect(stub.send(:benchmark_memory_usage)).to eq(
        { note: "Peak RSS was not measured in this run" },
      )
    end

    it "reports measured peak RSS when /usr/bin/time output is available" do
      stub = Class.new(PerformanceBenchmarker) do
        def mermaid_available? = false
        def measure_peak_rss(_command) = 104_857_600
      end.new(iterations: 1, startup_runs: 1)
      expect(stub.send(:benchmark_memory_usage)).to eq(
        { etassia: { peak_rss_bytes: 104_857_600 } },
      )
    end
  end

  describe "Mermaid failure handling" do
    around do |example|
      original_application = Rake.application
      Rake.application = Rake::Application.new
      load File.expand_path("../../tasks/benchmark.rake", __dir__)
      example.run
    ensure
      Rake.application = original_application
    end

    let(:failing_benchmarker) do
      Class.new(PerformanceBenchmarker) do
        def mermaid_available? = true

        def capture_mermaid_worker(_mode, _argument) = nil

        def etassia_samples(_source) = [0.001, 0.002, 0.001]

        def batch_sources
          ["graph TD\nA-->B\n", "pie\n  \"a\": 1\n"]
        end
      end.new(iterations: 3, startup_runs: 1)
    end

    it "reports no Mermaid timing for a single render when the worker fails" do
      results = failing_benchmarker.send(:benchmark_single_renders)
      expect(results).not_to be_empty
      expect(results.values.map { |data| data[:mermaid_time] }).to all(be_nil)
      expect(results.values.map { |data| data[:mermaid_stats] }).to all(be_nil)
    end

    it "omits mermaid_total from a batch render when the worker fails" do
      results = failing_benchmarker.send(:benchmark_batch_renders)
      expect(results[:etassia_total]).not_to be_nil
      expect(results).not_to have_key(:mermaid_total)
      expect(results).not_to have_key(:mermaid_per_diagram)
    end

    let(:failed_results) do
      {
        system_info: {
          ruby_version: "0", platform: "x", etassia_version: "0",
          mermaid_version: "not installed", node_version: "unknown",
          cpu_info: "x", iterations: 1, startup_runs: 1,
          timestamp: Time.now.iso8601,
        },
        single_diagram: {
          flowchart: {
            etassia_time: 0.01,
            etassia_stats: { count: 1, mean: 0.01, median: 0.01, p95: 0.01 },
            mermaid_time: nil,
            mermaid_stats: nil,
          },
        },
        batch_rendering: {
          diagram_count: 50,
          etassia_total: 0.5,
          etassia_per_diagram: 0.01,
          etassia_throughput: 100.0,
        },
        memory_usage: { note: "Peak RSS was not measured in this run" },
        startup_time: { etassia: 0.5, mermaid: nil },
      }
    end

    it "generates a report from a failed batch without raising " \
       "(regression for the nil-division crash)" do
      expect do
        failing_benchmarker.send(:generate_report, failed_results)
      end.not_to raise_error
    end

    it "marks absent timings in the failed batch report as not measured" do
      report = failing_benchmarker.send(:generate_report, failed_results)
      expect(report).to include("not measured")
      expect(report).to include("Peak RSS was not measured in this run")
    end

    it "raises if the Etassia subprocess itself fails " \
       "(not an external-tool flake)" do
      stub = Class.new(PerformanceBenchmarker) do
        def etassia_cold_command
          [RbConfig.ruby, "-e", "exit 1"]
        end
      end.new(iterations: 1, startup_runs: 1)
      expect { stub.send(:benchmark_startup_time) }
        .to raise_error(/Etassia subprocess startup benchmark failed/)
    end
  end
end
# rubocop:enable Layout/LineLength, RSpec/ExampleLength, RSpec/LetBeforeExamples, RSpec/ScatteredLet, Style/TrailingCommaInHashLiteral
