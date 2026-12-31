# frozen_string_literal: true

# rubocop:disable Layout/LineLength, Metrics, RSpec/ExampleLength, RSpec/MultipleExpectations
require "spec_helper"

RSpec.describe Etassia::Notation::Mermaid::ThemeConfig do
  let(:source) do
    "%%{init: {'theme': 'dark'}}%%\nflowchart TD\n  A[Start] --> B[End]\n"
  end
  let(:plain) { "flowchart TD\n  A[Start] --> B[End]\n" }
  let(:dark) { "%%{init: {'theme': 'dark'}}%%" }
  let(:base) { "%%{init: {'theme': 'base'}}%%" }
  let(:variables_directive) do
    %(%%{init: {"themeVariables": {"primaryColor": "#ff0000"}}}%%)
  end

  it "reads the theme from an init directive" do
    expect(described_class.theme([dark])).to eq("dark")
  end

  it "maps base to the default palette" do
    expect(described_class.theme([base])).to eq("default")
  end

  it "maps Mermaid 13 theme aliases" do
    expect(described_class.theme(["%%{init: {'theme': 'neo-dark'}}%%"]))
      .to eq("dark")
  end

  it "reads config.theme from frontmatter" do
    frontmatter = Etassia::Source::Frontmatter.new("config:\n  theme: dark\n")

    expect(described_class.named(frontmatter.config_theme)).to eq("dark")
  end

  it "applies frontmatter theme to flowchart output" do
    src = "---\nconfig:\n  theme: dark\n---\nflowchart TD\n  A --> B\n"

    expect(Etassia::Engine.new.render(src)).to include("#2d2d30")
  end

  it "applies a built-in theme from an init directive" do
    expect(Etassia::Engine.new.render(source)).to include("#2d2d30")
  end

  it "lets an explicit render option override the directive" do
    expect(Etassia::Engine.new.render(source, theme: "default"))
      .not_to include("#2d2d30")
  end

  it "renders the base directive like the default palette" do
    base = source.sub("'dark'", "'base'")

    expect(Etassia::Engine.new.render(base)).to eq(Etassia::Engine.new.render(plain))
  end

  it "reads a fontFamily init directive" do
    directive = "%%{init: {\"fontFamily\": \"Courier\"}}%%"

    expect(described_class.font_family([directive])).to eq("Courier")
  end

  it "maps additional themeVariables keys" do
    variables = %({"nodeBorder": "#123456", "noteBkgColor": "#abcdef"})
    directive = %(%%{init: {"themeVariables": #{variables}}}%%)

    expect(described_class.theme_variables([directive]))
      .to eq(node_stroke: "#123456", note_fill: "#abcdef")
  end

  it "reads themeVariables color overrides" do
    directive = %(%%{init: {"themeVariables": {"primaryColor": "#ff0000"}}}%%)

    expect(described_class.theme_variables([directive]))
      .to eq(node_fill: "#ff0000")
  end

  it "applies themeVariables to flowchart output" do
    src = "#{variables_directive}\nflowchart TD\n  A --> B\n"

    expect(Etassia::Engine.new.render(src)).to include('fill="#ff0000"')
  end

  it "applies fontFamily to the flowchart output" do
    src = "%%{init: {\"fontFamily\": \"Courier\"}}%%\nflowchart TD\n  A --> B\n"

    expect(Etassia::Engine.new.render(src)).to include('font-family="Courier"')
  end

  def init_directive(yaml)
    "%%{init: #{yaml}}%%"
  end

  it "handles empty, unknown, malformed and nested theme directives" do
    expect(described_class.theme([])).to be_nil
    expect(described_class.theme([plain])).to be_nil
    expect(described_class.theme([init_directive("'theme': 'nope'")])).to be_nil
    expect(described_class.theme([init_directive("'x'")])).to be_nil
    expect(described_class.theme([init_directive("'{'")])).to be_nil
    expect(described_class.theme([init_directive("'config': {'theme': 'dark'}")])).to eq("dark")
    expect(described_class.theme(["%%{init: {'theme': 'light'}}%%", plain])).to eq("light")
    expect(described_class.theme(["%%{init: {'theme': 'light'}}%%", dark])).to eq("dark")
  end

  it "handles named theme lookups" do
    expect([described_class.named(nil), described_class.named("missing"), described_class.named("DARK")])
      .to eq([nil, nil, "dark"])
  end

  it "handles empty, malformed and missing themeVariables" do
    expect(described_class.theme_variables([])).to eq({})
    expect(described_class.theme_variables([plain])).to eq({})
    expect(described_class.theme_variables([init_directive("'x'")])).to eq({})
    expect(described_class.theme_variables([init_directive("{'themeVariables': 'x'}")])).to eq({})
    expect(described_class.theme_variables([init_directive("'{'")])).to eq({})
    variables = init_directive("{'themeVariables': {'unknown': 'x', 'primaryColor': ' '}}")
    expect(described_class.theme_variables([variables])).to eq({})
  end

  it "handles empty, malformed and nested fontFamily directives" do
    expect(described_class.font_family([])).to be_nil
    expect(described_class.font_family([plain])).to be_nil
    expect(described_class.font_family([init_directive("'x'")])).to be_nil
    expect(described_class.font_family([init_directive("{'fontFamily': '  '}")])).to be_nil
    expect(described_class.font_family([init_directive("'{'")])).to be_nil
    nested = init_directive("{'config': {'fontFamily': 'Mono'}}")
    expect(described_class.font_family([nested])).to eq("Mono")
  end

  it "applies explicit engine themes and unknown variables safely" do
    expect(Etassia::Engine.new(theme: "dark").render(plain)).to include("#2d2d30")
    src = "#{init_directive("{'themeVariables': {'unknown': 'x'}}")}\nflowchart TD\n  A --> B\n"
    expect(Etassia::Engine.new.render(src)).to include("<svg")
  end

  it "accepts theme symbols, theme objects, hashes and unknown values" do
    engine = Etassia::Engine.new
    dark = Etassia::Theme::Registry.get(:dark)
    expect(engine.render(plain, theme: :dark)).to include("#2d2d30")
    expect(engine.render(plain, theme: dark)).to include("#2d2d30")
    expect(engine.render(plain, theme: { colors: dark.colors })).to include("<svg")
    expect(engine.render(plain, theme: 123)).to include("<svg")
  end

  it "honors verbose, today and logger settings" do
    logger = Logger.new(StringIO.new)
    engine = Etassia::Engine.new(verbose: true, today: Date.new(2027, 1, 1), logger: logger)
    out = engine.render(plain, verbose: true, today: Date.new(2027, 1, 2))
    expect(out).to include("<svg")
  end

  it "reads config_theme from frontmatter safely" do
    fm = Etassia::Source::Frontmatter
    expect(fm.new("title: x\n").config_theme).to be_nil
    expect(fm.new("config:\n  theme: 3\n").config_theme).to be_nil
    expect(fm.new("config: nope\n").config_theme).to be_nil
    expect(fm.new("config:\n  theme: light\n").config_theme).to eq("light")
  end
end
# rubocop:enable Layout/LineLength, Metrics, RSpec/ExampleLength, RSpec/MultipleExpectations
