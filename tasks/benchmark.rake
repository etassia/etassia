# frozen_string_literal: true

# rubocop:disable Layout/LineLength, Metrics, Layout/FirstHashElementIndentation, Style/HashSyntax, Performance/StringInclude
require "benchmark"
require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "etassia"

namespace :benchmark do
  desc "Run performance benchmark comparing Etassia vs Mermaid 13 deterministic Node"
  task :compare do
    puts "Etassia Performance Benchmark"
    puts "=" * 80
    puts

    benchmarker = PerformanceBenchmarker.new
    results = benchmarker.run_full_benchmark

    results[:json_path] = benchmarker.save_json(results, "docs/performance-benchmark.json")
    benchmarker.save_results(results, "docs/PERFORMANCE_BENCHMARK.adoc")

    puts "\nBenchmark complete! Results saved to docs/PERFORMANCE_BENCHMARK.adoc"
  end

  desc "Quick benchmark with sample diagrams"
  task :quick do
    puts "Etassia Quick Benchmark"
    puts "=" * 80
    puts

    benchmarker = PerformanceBenchmarker.new
    results = benchmarker.run_quick_benchmark
    benchmarker.print_summary(results)
  end
end

# Performance benchmarking class. Warm single-diagram timings are taken
# in-process after warm-up; startup timings spawn a fresh process per run;
# batch rendering is one timed pass over 50 deterministic diagrams; memory is
# peak RSS measured by /usr/bin/time around one fresh render per tool.
class PerformanceBenchmarker
  BENCHMARK_DIR = "tmp/benchmark"
  REPORT_CELL_INDENT = "      "
  BENCHMARK_ROOT = File.expand_path("..", __dir__).freeze
  DEFAULT_ITERATIONS = 25
  WARMUP_RENDERS = 2
  BATCH_COUNT = 50
  MERMAID_PACKAGE_PATH = "node_modules/mermaid/package.json"
  WORKER_PATH = "scripts/benchmark_mermaid.mjs"

  SAMPLE_DIAGRAMS = {
    flowchart: <<~MERMAID,
      flowchart TD
          A[Start] --> B{Decision}
          B -->|Yes| C[Process 1]
          B -->|No| D[Process 2]
          C --> E[End]
          D --> E
    MERMAID
    sequence: <<~MERMAID,
      sequenceDiagram
          participant Alice
          participant Bob
          Alice->>Bob: Hello Bob
          Bob->>Alice: Hi Alice
          Alice->>Bob: How are you?
          Bob->>Alice: I'm good, thanks!
    MERMAID
    class: <<~MERMAID,
      classDiagram
          class Animal {
              +String name
              +int age
              +makeSound()
          }
          class Dog {
              +String breed
              +bark()
          }
          Animal <|-- Dog
    MERMAID
    gantt: <<~MERMAID,
      gantt
          title Project Timeline
          dateFormat YYYY-MM-DD
          section Planning
          Requirements : 2024-01-01, 30d
          Design : after Requirements, 20d
          section Development
          Implementation : after Design, 60d
          Testing : after Implementation, 30d
    MERMAID
    pie: <<~MERMAID,
      pie title Sales Distribution
          "Product A" : 45
          "Product B" : 30
          "Product C" : 25
    MERMAID
  }.freeze

  attr_reader :iterations, :startup_runs

  def initialize(iterations: Integer(ENV.fetch("BENCH_ITERATIONS", DEFAULT_ITERATIONS)),
                 startup_runs: Integer(ENV.fetch("BENCH_STARTUP_RUNS", "5")))
    @iterations = iterations
    @startup_runs = startup_runs
    FileUtils.mkdir_p(BENCHMARK_DIR)
  end

  def run_full_benchmark
    {
      system_info: gather_system_info,
      single_diagram: benchmark_single_renders,
      batch_rendering: benchmark_batch_renders,
      memory_usage: benchmark_memory_usage,
      startup_time: benchmark_startup_time,
    }
  end

  def run_quick_benchmark
    unless mermaid_available?
      puts "Pinned Mermaid 13 dependency not found. Install with:"
      puts "  npm ci"
      puts "\nRunning Etassia-only benchmark...\n"
      return benchmark_etassia_only
    end

    {
      system_info: gather_system_info,
      single: benchmark_single_renders,
      startup: benchmark_startup_time,
    }
  end

  def save_results(results, output_file)
    File.write(output_file, generate_report(results))
  end

  def save_json(results, output_file)
    payload = json_safe(results)
    File.write(output_file, "#{JSON.pretty_generate(payload)}\n")
    output_file
  end

  def print_summary(results)
    print_summary_header
    print_single_summary(results[:single] || results[:single_diagram]) if results[:single] || results[:single_diagram]
    print_startup_summary(results[:startup] || results[:startup_time]) if results[:startup] || results[:startup_time]
  end

  def print_summary_header
    puts "\n#{'=' * 80}"
    puts "BENCHMARK SUMMARY"
    puts "=" * 80
  end

  def print_single_summary(results)
    puts "\nSingle Diagram Rendering (median, p95):"
    results.each do |type, data|
      etassia = data[:etassia_stats]
      mermaid = data[:mermaid_stats]
      line = "  #{type}: Etassia #{format_time(etassia[:median])} " \
             "(p95 #{format_time(etassia[:p95])})"
      if mermaid
        line += " | Mermaid #{format_time(mermaid[:median])} " \
                "(p95 #{format_time(mermaid[:p95])})"
      end
      puts line
    end
  end

  def print_startup_summary(results)
    puts "\nStartup Time (fresh process, average):"
    puts "  Etassia:  #{format_time(results[:etassia])}"
    return unless results[:mermaid]

    puts "  Mermaid:  #{format_time(results[:mermaid])}"
  end

  def single_speedup(data, key: :median)
    etassia = data.dig(:etassia_stats, key)
    mermaid = data.dig(:mermaid_stats, key)
    return nil unless etassia && mermaid && etassia.positive?

    mermaid / etassia
  end

  private

  def mermaid_available?
    File.file?(mermaid_package_path) && node_available?
  end

  def mermaid_package_path
    File.join(BENCHMARK_ROOT, MERMAID_PACKAGE_PATH)
  end

  def node_available?
    system(subprocess_env, "node", "--version", out: File::NULL, err: File::NULL) ? true : false
  rescue SystemCallError
    false
  end

  # A benchmark child is a fresh process measuring the library itself, not a
  # nested `bundle exec`; drop the parent Bundler/Ruby load switches so the
  # child loads the -I checkout without activating Bundler twice.
  def subprocess_env
    {
      "RUBYOPT" => nil,
      "RUBYLIB" => nil,
      "BUNDLE_GEMFILE" => nil,
      "BUNDLE_BIN_PATH" => nil,
      "BUNDLER_SETUP" => nil,
    }
  end

  def mermaid_version
    return "not installed" unless File.file?(mermaid_package_path)

    JSON.parse(File.read(mermaid_package_path)).fetch("version")
  rescue JSON::ParserError, KeyError
    "unknown"
  end

  def node_version
    out, status = Open3.capture2(subprocess_env, "node", "--version")
    status.success? ? out.strip : "unknown"
  rescue Errno::ENOENT
    "unknown"
  end

  def gather_system_info
    cpu_info = `sysctl -n machdep.cpu.brand_string 2>/dev/null || \
                lscpu 2>/dev/null | grep 'Model name' || echo 'Unknown'`.strip
    {
      ruby_version: RUBY_VERSION,
      platform: RUBY_PLATFORM,
      etassia_version: Etassia::VERSION,
      mermaid_version: mermaid_version,
      node_version: node_version,
      cpu_info: cpu_info,
      iterations: iterations,
      startup_runs: startup_runs,
      timestamp: Time.now.iso8601,
    }
  end

  def benchmark_single_renders
    mermaid_samples = mermaid_available? ? mermaid_warm_samples(SAMPLE_DIAGRAMS) : nil
    SAMPLE_DIAGRAMS.to_h do |type, source|
      samples = etassia_samples(source)
      stats = stats_for(samples)
      m_samples = mermaid_samples && mermaid_samples[type.to_s]
      m_stats = m_samples && stats_for(m_samples)
      [type, {
        etassia_samples: samples,
        etassia_time: stats[:mean],
        etassia_stats: stats,
        mermaid_samples: m_samples,
        mermaid_time: m_stats && m_stats[:mean],
        mermaid_stats: m_stats,
      }]
    end
  end

  def benchmark_single(source, _type = nil)
    samples = etassia_samples(source)
    stats = stats_for(samples)
    { etassia_time: stats[:mean], etassia_stats: stats }
  end

  def benchmark_etassia_only
    {
      single: SAMPLE_DIAGRAMS.to_h do |type, source|
        stats = stats_for(etassia_samples(source))
        [type, { etassia_time: stats[:mean], etassia_stats: stats }]
      end,
    }
  end

  def etassia_samples(source)
    WARMUP_RENDERS.times { Etassia.render(source) }
    Array.new(iterations) do
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      Etassia.render(source)
      Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    end
  end

  def mermaid_warm_samples(sources)
    request_file = File.join(BENCHMARK_DIR, "mermaid-warm.json")
    File.write(request_file, JSON.generate({
      sources: sources.transform_keys(&:to_s),
      iterations: iterations,
      warmup: WARMUP_RENDERS,
    }))
    out = capture_mermaid_worker("warm", request_file)
    return nil unless out

    data = JSON.parse(out)
    samples = data.fetch("samples")
    sources.keys.to_h do |type|
      values = samples.fetch(type.to_s).map { |ms| ms / 1000.0 }
      [type.to_s, values]
    end
  rescue JSON::ParserError, KeyError
    nil
  end

  def capture_mermaid_worker(mode, argument)
    out, status = Open3.capture2e(
      subprocess_env, "node", File.join(BENCHMARK_ROOT, WORKER_PATH), mode, argument
    )
    status.success? ? out : nil
  rescue SystemCallError
    nil
  end

  def benchmark_batch_renders
    sources = batch_sources
    sources.each { |source| Etassia.render(source) }
    etassia_total = benchmark_monotonic do
      sources.each { |source| Etassia.render(source) }
    end
    result = batch_result(etassia_total, sources.size)
    return result unless mermaid_available?

    request_file = File.join(BENCHMARK_DIR, "mermaid-batch.json")
    File.write(request_file, JSON.generate({ sources: sources, warmup: 1 }))
    out = capture_mermaid_worker("batch", request_file)
    return result unless out

    data = JSON.parse(out)
    mermaid_total = data.fetch("total_ms") / 1000.0
    result.merge(batch_result(mermaid_total, sources.size, prefix: :mermaid))
  rescue JSON::ParserError, KeyError
    result
  end

  def batch_sources
    Array.new(BATCH_COUNT) { |index| SAMPLE_DIAGRAMS.values[index % SAMPLE_DIAGRAMS.size] }
  end

  def batch_result(total, count, prefix: :etassia)
    {
      diagram_count: count,
      :"#{prefix}_total" => total,
      :"#{prefix}_per_diagram" => total / count,
      :"#{prefix}_throughput" => count / total,
    }
  end

  def benchmark_monotonic
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    yield
    Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
  end

  def benchmark_memory_usage
    etassia_bytes = measure_peak_rss(etassia_cold_command)
    mermaid_bytes = mermaid_available? ? measure_peak_rss(mermaid_cold_command) : nil
    result = {}
    result[:etassia] = { peak_rss_bytes: etassia_bytes } if etassia_bytes
    result[:mermaid] = { peak_rss_bytes: mermaid_bytes } if mermaid_bytes
    if result.empty?
      { note: "Peak RSS was not measured in this run" }
    else
      if etassia_bytes.nil? || (mermaid_available? && mermaid_bytes.nil?)
        result[:note] = "Peak RSS measurement unavailable for at least one tool in this run"
      end
      result
    end
  end

  def measure_peak_rss(command)
    return nil unless File.executable?("/usr/bin/time")

    flag = RbConfig::CONFIG["host_os"].match?(/darwin/) ? "-l" : "-v"
    out, status = Open3.capture2e(subprocess_env, "/usr/bin/time", flag, *command)
    status.success? ? parse_peak_rss(out) : nil
  rescue SystemCallError
    nil
  end

  def parse_peak_rss(output)
    if (match = output.match(/^\s*(\d+)\s+maximum resident set size/i))
      match[1].to_i
    elsif (match = output.match(/Maximum resident set size \(kbytes\):\s*(\d+)/i))
      match[1].to_i * 1024
    end
  end

  def benchmark_startup_time
    etassia_startup = benchmark_etassia_startup
    mermaid_startup = benchmark_mermaid_startup
    {
      etassia: etassia_startup,
      mermaid: mermaid_startup,
    }
  end

  def benchmark_etassia_startup
    average_command_seconds(
      etassia_cold_command,
      "Etassia subprocess startup benchmark failed -- a fresh " \
      "`ruby -retassia` process could not render; this is not the " \
      "external Mermaid tool, so fix the gem load rather than trusting " \
      "any number from this run",
    )
  end

  def benchmark_mermaid_startup
    return nil unless mermaid_available?

    average_command_seconds(mermaid_cold_command)
  end

  def average_command_seconds(command, failure_message = nil)
    times = Array.new(startup_runs) do
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      ok = system(subprocess_env, *command, out: File::NULL, err: File::NULL)
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      if !ok
        raise failure_message if failure_message

        return nil
      end
      elapsed
    end
    times.sum / times.size
  end

  def etassia_cold_command
    [
      RbConfig.ruby,
      "-I",
      File.join(BENCHMARK_ROOT, "lib"),
      "-retassia",
      "-e",
      'Etassia.render("graph TD\nA-->B")',
    ]
  end

  def mermaid_cold_command
    ensure_cold_input
    ["node", File.join(BENCHMARK_ROOT, WORKER_PATH), "cold", cold_input_path]
  end

  def cold_input_path
    File.join(BENCHMARK_DIR, "cold.mmd")
  end

  def ensure_cold_input
    File.write(cold_input_path, "flowchart TD\n  A[Start] --> B[End]\n")
  end

  def stats_for(samples)
    sorted = samples.sort
    mid = sorted.size / 2
    median = sorted.size.odd? ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2.0
    p95_index = [(0.95 * sorted.size).ceil - 1, 0].max
    {
      count: samples.size,
      mean: samples.sum / samples.size,
      median: median,
      p95: sorted[p95_index],
    }
  end

  def json_safe(value)
    case value
    when Hash
      value.each_with_object({}) { |(k, v), out| out[k.to_s] = json_safe(v) }
    when Array then value.map { |v| json_safe(v) }
    when Time then value.iso8601
    else value
    end
  end

  def generate_report(results)
    report_header(results[:system_info]) +
      report_measurements(results) +
      report_analysis(results) +
      report_reproduction(results)
  end

  def report_header(system)
    <<~ADOC
      ---
      layout: default
      title: Performance Benchmark
      nav_order: 7
      description: "Reproduce Etassia's dated Mermaid 13 comparison run"
      permalink: /performance-benchmark/
      ---

      = Etassia Performance Benchmark Report
      :toc:
      :toclevels: 2

      == Overview

      This document compares Etassia's Ruby reference renderer with Mermaid
      13.0.0 running through its deterministic, DOM-free Node API (no Chromium
      or browser process). Every figure below comes from one run on one machine.

      == System Information

      *Benchmark Date:* #{system[:timestamp]}

      *System Configuration:*

      * Ruby Version: #{system[:ruby_version]}
      * Platform: #{system[:platform]}
      * Etassia Version: #{system[:etassia_version]}
      * Mermaid Version: #{system[:mermaid_version]} (deterministic Node API)
      * Node Version: #{system[:node_version]}
      * CPU: #{system[:cpu_info]}
      * Iterations: #{system[:iterations]} timed renders per diagram after #{WARMUP_RENDERS} warm-up renders
      * Startup runs: #{system[:startup_runs]} fresh process launches per tool

      == Benchmark Methodology

      All benchmarks were performed:

      * Single-diagram timings: in-process render calls; median and p95 over timed renders after warm-up
      * Startup timings: wall time of a fresh process rendering one small flowchart, averaged over fresh runs
      * Batch rendering: one timed pass over #{BATCH_COUNT} deterministic diagrams after one warm-up pass
      * Memory: peak resident set size recorded by `/usr/bin/time` around one fresh render per tool
      * Using identical input diagrams, on the same system, with default settings

    ADOC
  end

  def report_measurements(results)
    <<~ADOC
      == Single Diagram Rendering

      Warm in-process render time per diagram (median, with p95 in parentheses):

      [cols="2,2,2,2"]
      |===
      |Diagram Type |Etassia |Mermaid.js |Speedup (median)

      #{single_report_rows(results[:single_diagram])}
      |===

      *Average median speedup:* #{calculate_average_speedup(results[:single_diagram])}

      == Batch Rendering Performance

      #{batch_report(results[:batch_rendering])}

      == Startup Time

      #{startup_report(results[:startup_time])}

      == Memory Usage

      #{memory_report(results[:memory_usage])}

    ADOC
  end

  def single_report_rows(results)
    results.map do |type, data|
      etassia = data[:etassia_stats]
      mermaid = data[:mermaid_stats]
      mermaid_cell = mermaid ? "#{format_time(mermaid[:median])} (p95 #{format_time(mermaid[:p95])})" : "not measured"
      speedup = single_speedup(data) ? speedup_label(single_speedup(data)) : "N/A"
      "\n#{REPORT_CELL_INDENT}|#{type}\n" \
        "#{REPORT_CELL_INDENT}|#{format_time(etassia[:median])} (p95 #{format_time(etassia[:p95])})\n" \
        "#{REPORT_CELL_INDENT}|#{mermaid_cell}\n" \
        "#{REPORT_CELL_INDENT}|#{speedup}"
    end.join("\n")
  end

  def batch_report(batch)
    return "*Batch benchmarking not run*" if batch.nil? || batch.empty?

    rows = batch_rows(batch, :etassia)
    mermaid_total = batch[:mermaid_total]
    mermaid_cell = mermaid_total ? format_time(mermaid_total) : "not measured"
    mermaid_per = batch[:mermaid_per_diagram] ? format_time(batch[:mermaid_per_diagram]) : "not measured"
    mermaid_rate = batch[:mermaid_throughput] ? "#{batch[:mermaid_throughput].round(1)} diagrams/sec" : "not measured"
    speedup = mermaid_total && batch[:etassia_total].positive? ? speedup_label(mermaid_total / batch[:etassia_total]) : "not measured"

    <<~BATCH
      Performance rendering #{batch[:diagram_count]} diagrams:

      [cols="2,2,2"]
      |===
      |Metric |Etassia |Mermaid.js

      |Total Time
      |#{format_time(rows[:total])}
      |#{mermaid_cell}

      |Per Diagram
      |#{format_time(rows[:per])}
      |#{mermaid_per}

      |Throughput
      |#{rows[:rate]} diagrams/sec
      |#{mermaid_rate}

      |Speedup
      |#{speedup}
      |-
      |===

    BATCH
  end

  def batch_rows(batch, prefix)
    {
      total: batch[:"#{prefix}_total"],
      per: batch[:"#{prefix}_per_diagram"],
      rate: batch[:"#{prefix}_throughput"].round(1),
    }
  end

  def startup_report(startup)
    mermaid_cell = startup[:mermaid] ? format_time(startup[:mermaid]) : "not measured"
    speedup = if startup[:mermaid] && startup[:etassia].positive?
                speedup_label(startup[:mermaid] / startup[:etassia])
              else
                "not measured"
              end
    <<~ADOC.chomp
      Fresh process startup (time to import and render the first flowchart, average):

      [cols="2,2"]
      |===
      |Tool |Average Startup Time

      |Etassia
      |#{format_time(startup[:etassia])}

      |Mermaid.js
      |#{mermaid_cell}
      |===

      *Startup speedup:* #{speedup}
    ADOC
  end

  def memory_report(memory)
    return "Memory usage was not measured in this run\n" if memory.nil? || memory.empty?

    if memory[:note] && memory[:etassia].nil? && memory[:mermaid].nil?
      return "Note: #{memory[:note]}\n"
    end

    etassia = memory[:etassia] ? format_memory(memory[:etassia][:peak_rss_bytes]) : "not measured"
    mermaid = memory[:mermaid] ? format_memory(memory[:mermaid][:peak_rss_bytes]) : "not measured"
    note = memory[:note] ? "\nNote: #{memory[:note]}\n" : ""
    <<~MEMORY
      Peak resident set size around one fresh render:

      [cols="2,2"]
      |===
      |Tool |Peak RSS

      |Etassia
      |#{etassia}

      |Mermaid.js
      |#{mermaid}
      |===
      #{note}
    MEMORY
  end

  def format_memory(bytes)
    "#{(bytes / (1024.0 * 1024.0)).round(1)} MiB (#{bytes} bytes)"
  end

  def report_analysis(results)
    average = calculate_average_speedup(results[:single_diagram])
    <<~ADOC
      == Analysis

      === Key Findings

      *Measured Results:*

      #{findings_report(results, average)}

      === Architectural Differences

      These are structural facts about the two tools, not a restatement of the
      measured numbers above -- a difference here does not imply a "faster" result
      on every metric or every machine.

      . *No Browser Overhead:* Both tools render without a browser in this run;
        Mermaid was exercised through its DOM-free deterministic Node API.
      . *No Node.js Runtime Required for Etassia:* Etassia renders in Ruby (or
        the optional Rust native runtime); the comparison includes Node process
        startup for Mermaid.
      . *In-Process SVG Generation:* No IPC or separate browser process per diagram.
      . *Batch Rendering:* One Ruby process renders all diagrams in the batch.

      === Where This Can Matter

      . *CI/CD Pipelines:* No Chromium or browser binary to install for Etassia.
      . *Batch Documentation Generation:* No per-diagram process launch overhead.
      . *Server-Side Rendering:* In-process rendering inside a Ruby application.

      === When to Consider Mermaid.js

      . *Interactive Features:* Browser-based editing and interaction.
      . *Live Preview:* Real-time diagram editing in a browser.
      . *Client-Side Rendering:* When rendering must happen in the browser.

    ADOC
  end

  def report_reproduction(results)
    <<~ADOC
      == Reproduction

      To reproduce these benchmarks:

      [source,shell]
      ----
      # Install the pinned Mermaid 13 oracle dependency (no Chromium)
      npm ci

      # Run full benchmark
      bundle exec rake benchmark:compare

      # Run quick benchmark
      bundle exec rake benchmark:quick
      ----

      == Conclusion

      Measured against Mermaid 13.0.0 deterministic Node on this machine:

      #{conclusion_lines(results).join("\n")}

      These are single-machine measurements from one run, not a general claim; reproduce
      with the commands above before citing a number elsewhere.

      ---

      _Benchmark generated by Etassia Performance Suite_
    ADOC
  end

  def conclusion_lines(results)
    lines = []
    average = calculate_average_speedup(results[:single_diagram])
    lines << "* **#{average}** warm rendering, averaged over the sample diagrams above" if average != "N/A"
    startup = results[:startup_time]
    if startup[:mermaid] && startup[:etassia].positive?
      lines << "* **Cold start: #{startup_ratio_label(startup)}** than launching Mermaid in a fresh Node process"
    end
    memory = results[:memory_usage]
    if memory.is_a?(Hash) && memory[:etassia] && memory[:mermaid]
      lines << "* **Peak RSS:** Etassia #{format_memory(memory[:etassia][:peak_rss_bytes])}, " \
               "Mermaid #{format_memory(memory[:mermaid][:peak_rss_bytes])}"
    elsif memory.is_a?(Hash) && memory[:note]
      lines << "* **Peak RSS:** #{memory[:note]}"
    end
    lines << "* **In-process Ruby integration** (no Node.js required at render time)"
    lines
  end

  def startup_ratio_label(startup)
    speedup_label(startup[:mermaid] / startup[:etassia])
  end

  def findings_report(results, average)
    lines = []
    lines << ". *Rendering Speed:* #{average} median warm rendering on average for single diagrams" if average != "N/A"
    batch = results[:batch_rendering]
    if batch && batch[:mermaid_total]
      speedup = batch[:mermaid_total] / batch[:etassia_total]
      lines << ". *Batch Processing:* #{speedup_label(speedup)} for rendering #{batch[:diagram_count]} diagrams"
    end
    startup = results[:startup_time]
    if startup[:mermaid] && startup[:etassia].positive?
      lines << ". *Startup Time (cold start):* #{speedup_label(startup[:mermaid] / startup[:etassia])}"
    end
    memory = results[:memory_usage]
    if memory.is_a?(Hash) && memory[:etassia] && memory[:mermaid]
      lines << ". *Peak RSS:* Etassia #{format_memory(memory[:etassia][:peak_rss_bytes])}, " \
               "Mermaid #{format_memory(memory[:mermaid][:peak_rss_bytes])}"
    end
    lines << ". *Dependencies:* No browser or Chromium required for either tool in this configuration"
    lines.join("\n")
  end

  def calculate_average_speedup(single_results)
    speedups = single_results.values.filter_map { |data| single_speedup(data) }
    return "N/A" if speedups.empty?

    speedup_label(speedups.sum / speedups.length)
  end

  def format_time(seconds)
    return "N/A" unless seconds

    if seconds < 0.001
      "#{(seconds * 1_000_000).round(0)}us"
    elsif seconds < 1
      "#{(seconds * 1000).round(2)}ms"
    else
      "#{seconds.round(3)}s"
    end
  end

  # A ratio below 1 means Etassia was slower, not faster by a fraction -- say
  # so plainly instead of printing e.g. "0.4x faster".
  def speedup_label(ratio)
    return "#{ratio.round(1)}x faster" if ratio >= 1

    "#{(1 / ratio).round(1)}x slower"
  end
end
# rubocop:enable Layout/LineLength, Metrics, Layout/FirstHashElementIndentation, Style/HashSyntax, Performance/StringInclude
