# frozen_string_literal: true

require "spec_helper"
require_relative "../support/native_equality"

# Runs only where `etassia-native` is installed and finds its shared library
# (the CI job `native-runtime`, or a local build via ETASSIA_NATIVE_LIB). It
# proves the Rust runtime and the Ruby pipeline write the same SVG bytes for
# the Mermaid corpus, one example per diagram type. Elsewhere it is skipped
# and the Ruby path is the one the rest of the suite covers.
RSpec.describe Etassia::Runtime do
  skipped = described_class.native? ? false : "etassia-native not loadable"

  it "loads the native runtime when ETASSIA_RUNTIME=rust demands it",
     skip: (ENV["ETASSIA_RUNTIME"] == "rust" ? false : "not demanded") do
    expect(described_class).to be_native
  end

  NativeEquality.paths_by_type.each do |type, paths|
    it "renders #{type} identically through Rust and Ruby", skip: skipped do
      tally = NativeEquality.compare(paths)
      warn "native #{type}: #{tally[:same]} same, " \
           "#{tally[:unported].size} unported"

      expect(tally[:different]).to eq([])
    end
  end

  it "renders the git ledger cohort identically through Rust and Ruby",
     skip: skipped do
    tally = NativeEquality.compare_git
    warn "native git: #{tally[:same]} same, #{tally[:unported].size} unported"

    expect(tally[:different]).to eq([])
  end

  it "renders the ditaa ledger cohort identically through Rust and Ruby",
     skip: skipped do
    tally = NativeEquality.compare_ditaa
    warn "native ditaa: #{tally[:same]} same, #{tally[:unported].size} unported"

    expect(tally[:different]).to eq([])
  end

  it "renders the archimate cohort identically through Rust and Ruby",
     skip: skipped do
    tally = NativeEquality.compare_component
    warn "native component: #{tally[:same]} same, " \
         "#{tally[:unported].size} unported"

    expect(tally[:different]).to eq([])
  end

  it "renders the use case cohort identically through Rust and Ruby",
     skip: skipped do
    tally = NativeEquality.compare_usecase
    warn "native usecase: #{tally[:same]} same, " \
         "#{tally[:unported].size} unported"

    expect(tally[:different]).to eq([])
  end

  it "renders the timing cohort identically through Rust and Ruby",
     skip: skipped do
    tally = NativeEquality.compare_timing
    warn "native timing: #{tally[:same]} same, " \
         "#{tally[:unported].size} unported"

    expect(tally[:different]).to eq([])
  end

  it "renders the gantt cohort identically through Rust and Ruby",
     skip: skipped do
    tally = NativeEquality.compare_gantt
    warn "native gantt: #{tally[:same]} same, #{tally[:unported].size} unported"

    expect(tally[:different]).to eq([])
  end

  it "renders the mindmap cohort identically through Rust and Ruby",
     skip: skipped do
    tally = NativeEquality.compare_mindmap
    warn "native mindmap: #{tally[:same]} same, " \
         "#{tally[:unported].size} unported"

    expect(tally[:different]).to eq([])
  end

  it "renders the activity cohort identically through Rust and Ruby",
     skip: skipped do
    tally = NativeEquality.compare_activity
    warn "native activity: #{tally[:same]} same, " \
         "#{tally[:unported].size} unported"

    expect(tally[:different]).to eq([])
  end

  it "renders the state cohort identically through Rust and Ruby",
     skip: skipped do
    tally = NativeEquality.compare_state
    warn "native state: #{tally[:same]} same, #{tally[:unported].size} unported"

    expect(tally[:different]).to eq([])
  end

  it "renders the class cohort identically through Rust and Ruby",
     skip: skipped do
    tally = NativeEquality.compare_class
    warn "native class: #{tally[:same]} same, #{tally[:unported].size} unported"

    expect(tally[:different]).to eq([])
  end

  it "renders the sequence cohort identically through Rust and Ruby",
     skip: skipped do
    tally = NativeEquality.compare_sequence
    warn "native sequence: #{tally[:same]} same, " \
         "#{tally[:unported].size} unported"

    expect(tally[:different]).to eq([])
  end

  it "renders a built-in theme identically through Rust and Ruby",
     skip: skipped do
    source = "flowchart TD\n  A[Start] --> B[End]\n"
    ruby = Etassia::Engine.new.render(source, { theme: "dark" })

    expect(described_class.render(source, { theme: "dark" })).to eq(ruby)
  end

  it "renders PlantUML options identically through Rust and Ruby",
     skip: skipped do
    source = "@startuml\nAlice -> Bob : hello\n@enduml\n"
    options = { notation: :plantuml }
    ruby = Etassia::Engine.new.render(source, options)

    expect(described_class.render(source, options)).to eq(ruby)
  end

  it "routes the grid option identically through Rust and Ruby",
     skip: skipped do
    source = "flowchart TD\n  A[Start] --> B[End]\n"
    ruby = Etassia::Engine.new.render(source)

    expect(described_class.render(source, { layout_engine: :grid }))
      .to eq(ruby)
  end

  it "routes the verbose option identically through Rust and Ruby",
     skip: skipped do
    source = "flowchart TD\n  A[Start] --> B[End]\n"
    ruby = Etassia::Engine.new.render(source)

    expect(described_class.render(source, { verbose: true })).to eq(ruby)
  end
end
