# frozen_string_literal: true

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
end
