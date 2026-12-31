# frozen_string_literal: true

require "spec_helper"

RSpec.describe Etassia::Accessibility do
  describe ".extract" do
    it "returns nil for a diagram without accessibility statements" do
      expect(described_class.extract("graph LR\n  A --> B\n")).to eq([nil, nil])
    end

    it "reads single-line title and description statements" do
      source = <<~MMD
        graph LR
          accTitle: Big decisions
          accDescr: Flow chart of the decision making process
          A --> B
      MMD

      expect(described_class.extract(source)).to eq(
        ["Big decisions", "Flow chart of the decision making process"],
      )
    end

    it "reads a multi-line description block and strips indentation" do
      source = <<~MMD
        gantt
          accTitle: Gantt Diagram
          accDescr {
            First line
          second line
          }
          dateFormat YYYY-MM-DD
      MMD

      expect(described_class.extract(source)).to eq(
        ["Gantt Diagram", "First line\nsecond line"],
      )
    end

    it "lets the last statement win and lets an empty one clear the value" do
      source = <<~MMD
        graph LR
          accTitle: First
          accTitle: Second
          accDescr: Kept
          accDescr:
          A --> B
      MMD

      expect(described_class.extract(source)).to eq(["Second", nil])
    end

    it "ignores statements inside comments and quoted text" do
      source = <<~MMD
        graph LR
          %% accTitle: Commented
          A["accTitle: Quoted"] --> B
          accTitle: Real
      MMD

      expect(described_class.extract(source)).to eq(["Real", nil])
    end

    it "ignores keywords from frontmatter" do
      source = <<~MMD
        ---
        config:
          accTitle: Frontmatter
        ---
        graph LR
          accTitle: Body
          A --> B
      MMD

      expect(described_class.extract(source)).to eq(["Body", nil])
    end
  end
end

RSpec.describe "accessibility metadata in rendered SVG" do
  let(:engine) { Etassia::Engine.new }

  it "marks every diagram as an image" do
    svg = engine.render("graph LR\n  A --> B\n")

    expect(svg).to include("\n role=\"img\"\n>")
    expect(svg).not_to include("aria-labelledby")
  end

  it "emits title and desc elements referenced by ARIA attributes" do
    source = <<~MMD
      graph LR
        accTitle: Big decisions
        accDescr: Flow chart of the decision making process
        A --> B
    MMD
    svg = engine.render(source)

    expect(svg).to include("\n role=\"img\"\n aria-labelledby=\"chart-title\"\n aria-describedby=\"chart-desc\"\n>")
    expect(svg).to include(
      "<title id=\"chart-title\">Big decisions</title>",
      "<desc id=\"chart-desc\">Flow chart of the decision making process</desc>",
    )
  end

  it "escapes XML markup inside title and description text" do
    source = "graph LR\n  accTitle: A & B <x>\n  accDescr: 1 < 2\n  A --> B\n"
    svg = engine.render(source)

    expect(svg).to include(
      "<title id=\"chart-title\">A &amp; B &lt;x&gt;</title>",
      "<desc id=\"chart-desc\">1 &lt; 2</desc>",
    )
  end
end
