# frozen_string_literal: true

# rubocop:disable Layout/LineLength, Metrics, RSpec/DescribeClass, RSpec/ExampleLength, RSpec/MultipleExpectations

require "spec_helper"

class StyledPlugin < FakeNotation::Plugin
  def initialize(id:, font_family: nil, theme_variables: nil)
    super(id: id, extensions: %w[.sf].freeze, prefix: "STYLED")
    @font_family = font_family
    @theme_variables = theme_variables
  end

  def parse(source)
    parsed = Etassia::Notation::Parsed.new(
      type: :fake_box, diagram: { notation: id, source: source },
      transform: FakeNotation::Layout, renderer: FakeNotation::Renderer
    )
    parsed = parsed.with_font_family(@font_family) unless @font_family.nil?
    parsed.with_theme_variables(@theme_variables) unless @theme_variables.nil?
  end
end

RSpec.describe "Branch coverage closures for engine, runtime and frontmatter" do
  let(:plain) { "flowchart TD\n  A[Start] --> B[End]\n" }

  it "covers engine option, notation and layout branches" do
    engine = Etassia::Engine.new
    expect(engine.render(plain, base_dir: "/tmp")).to include("<svg")
    expect(Etassia::Engine.new(notation: :mermaid).render(plain)).to include("<svg")
    expect(Etassia::Engine.new(notation: "mermaid").render(plain)).to include("<svg")
    expect(engine.render(plain, layout_engine: :grid)).to include("<svg")
    expect { engine.render(plain, layout_engine: :bogus) }
      .to raise_error(Etassia::Engine::PipelineError)
  end

  it "covers accessibility assignment branches" do
    src = "flowchart TD\n  accTitle: My title\n  accDescr: My descr\n  A --> B\n"
    expect(Etassia::Engine.new.render(src)).to include("My title", "My descr")
  end

  it "covers runtime mode and option branches" do
    old = ENV.fetch("ETASSIA_RUNTIME", nil)
    ENV["ETASSIA_RUNTIME"] = "auto"
    expect(Etassia::Runtime.mode).to eq("auto")
    ENV["ETASSIA_RUNTIME"] = "bogus"
    expect { Etassia::Runtime.mode }.to raise_error(ArgumentError)
    ENV["ETASSIA_RUNTIME"] = "ruby"
    expect(Etassia::Runtime.render(plain, {})).to be_nil
    ENV["ETASSIA_RUNTIME"] = "auto"
    expect(Etassia::Runtime.render(nil, {})).to be_nil
    expect(Etassia::Runtime.render(plain, { foo: 1 })).to be_nil
    expect(Etassia::Runtime.render(plain, { theme: "dark" })).to be_nil
    expect(Etassia::Runtime.render(plain, { theme: "bogus" })).to be_nil
    expect(Etassia::Runtime.render(plain, { theme: nil })).to be_nil
    expect(Etassia::Runtime.render(plain, { layout_engine: :grid })).to be_nil
    expect(Etassia::Runtime.render(plain, { layout_engine: :elk })).to be_nil
    expect(Etassia::Runtime.render(plain, { today: Date.new(2027, 1, 1) })).to be_nil
    expect(Etassia::Runtime.render(plain, { today: "x" })).to be_nil
    expect(Etassia::Runtime.render(plain, { verbose: true })).to be_nil
    expect(Etassia::Runtime.render(plain, { verbose: "x" })).to be_nil
    expect(Etassia::Runtime.render(plain, { notation: :mermaid })).to be_nil
  ensure
    ENV["ETASSIA_RUNTIME"] = old
  end

  it "covers frontmatter config_layout branches" do
    fm = Etassia::Source::Frontmatter
    expect(fm.new("title: x\n").config_layout).to be_nil
    expect(fm.new("config:\n  layout: elk\n").config_layout).to eq("elk")
    expect(fm.new("config:\n  layout: 3\n").config_layout).to be_nil
  end

  it "covers DOT graph rankdir invalid values" do
    dot = "digraph G { graph [rankdir=XX]; A -> B; }"
    expect(Etassia::Notation::Dot::Translator.new(dot).translate)
      .to include("flowchart TD")
  end

  it "covers runtime empty mode, nil verbose, invalid theme and strict decline" do
    old = ENV.fetch("ETASSIA_RUNTIME", nil)
    ENV["ETASSIA_RUNTIME"] = ""
    expect(Etassia::Runtime.mode).to eq("auto")
    ENV.delete("ETASSIA_RUNTIME")
    expect(Etassia::Runtime.mode).to eq("auto")
    ENV["ETASSIA_RUNTIME"] = "auto"
    expect(Etassia::Runtime.render(plain, { verbose: nil })).to be_nil
    expect(Etassia::Runtime.render(plain, { theme: 123 })).to be_nil
    Etassia::Runtime.reset!
    ENV["ETASSIA_RUNTIME"] = "rust"
    expect { Etassia::Runtime.render(plain, {}) }
      .to raise_error(Etassia::Engine::PipelineError)
  ensure
    ENV["ETASSIA_RUNTIME"] = old
  end

  include_context "with an isolated notation registry"

  it "covers empty font and empty theme variable branches" do
    Etassia::Notation.register(
      StyledPlugin.new(id: :styledempty, font_family: "", theme_variables: {}),
    )
    out = Etassia::Engine.new.render("STYLED x", notation: :styledempty)
    expect(out).to include("<svg")
  end

  it "covers unknown theme variable keys in variable_colors" do
    Etassia::Notation.register(
      StyledPlugin.new(id: :styledbogus, theme_variables: { bogus: "#fff" }),
    )
    out = Etassia::Engine.new.render("STYLED x", notation: :styledbogus)
    expect(out).to include("<svg")
  end

  it "covers nil typography themes with a font directive" do
    src = "%%{init: {\"fontFamily\": \"Mono\"}}%%\nflowchart TD\n  A --> B\n"
    out = Etassia::Engine.new(theme: Etassia::Theme.new).render(src)
    expect(out).to include("<svg")
  end

  it "covers non-ASCII whitespace text measurement and single-category bars" do
    expect(Etassia::TextMeasurement.measure("é\t", font_size: 10)[:width])
      .to be > 0
    src = "xychart-beta\n  x-axis [only]\n  y-axis 0 --> 10\n  bar [1]\n"
    expect(Etassia.render(src)).to include("<svg")
  end

  it "covers wrapped mindmap wedge bearings" do
    wedge = Etassia::Layout::MindmapCoseWedge.new(350, 10)
    expect(wedge.bearing).to be_between(-360, 360)
  end
end
# rubocop:enable Layout/LineLength, Metrics, RSpec/DescribeClass, RSpec/ExampleLength, RSpec/MultipleExpectations
