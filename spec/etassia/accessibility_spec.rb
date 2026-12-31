# frozen_string_literal: true

require "spec_helper"

RSpec.describe Etassia::Accessibility do
  describe ".extract" do
    it "returns nil without accessibility statements" do
      expect(described_class.extract("graph LR\n  A --> B\n")).to eq([nil, nil])
    end

    context "with single-line statements" do
      let(:source) do
        "graph LR\n  accTitle: Big decisions\n  " \
          "accDescr: Flow chart of the decision making process\n  A --> B\n"
      end

      it "reads title and description" do
        expect(described_class.extract(source)).to eq(
          ["Big decisions", "Flow chart of the decision making process"],
        )
      end
    end

    context "with a multi-line description block" do
      let(:source) do
        "gantt\n  accTitle: Gantt Diagram\n  accDescr {\n    " \
          "First line\n  second line\n  }\n  dateFormat YYYY-MM-DD\n"
      end

      it "strips indentation after newlines" do
        expect(described_class.extract(source)).to eq(
          ["Gantt Diagram", "First line\nsecond line"],
        )
      end
    end

    context "with repeated statements" do
      let(:source) do
        "graph LR\n  accTitle: First\n  accTitle: Second\n  " \
          "accDescr: Kept\n  accDescr:\n  A --> B\n"
      end

      it "lets the last statement win and empty clear the value" do
        expect(described_class.extract(source)).to eq(["Second", nil])
      end
    end

    context "with commented and quoted keywords" do
      let(:source) do
        "graph LR\n  %% accTitle: Commented\n  " \
          "A[\"accTitle: Quoted\"] --> B\n  accTitle: Real\n"
      end

      it "keeps only the real statement" do
        expect(described_class.extract(source)).to eq(["Real", nil])
      end
    end

    context "with frontmatter" do
      let(:source) do
        "---\nconfig:\n  accTitle: Frontmatter\n---\n" \
          "graph LR\n  accTitle: Body\n  A --> B\n"
      end

      it "ignores keywords from the frontmatter" do
        expect(described_class.extract(source)).to eq(["Body", nil])
      end
    end
  end

  describe "rendered SVG accessibility" do
    let(:engine) { Etassia::Engine.new }
    let(:labeled_source) do
      "graph LR\n  accTitle: Big decisions\n  " \
        "accDescr: Flow chart of the decision making process\n  A --> B\n"
    end
    let(:labeled_markup) do
      [
        "\n role=\"img\"\n aria-labelledby=\"chart-title\"\n " \
        "aria-describedby=\"chart-desc\"\n>",
        "<title id=\"chart-title\">Big decisions</title>",
        "<desc id=\"chart-desc\">Flow chart of the decision " \
        "making process</desc>",
      ]
    end
    let(:escaped_source) do
      "graph LR\n  accTitle: A & B <x>\n  accDescr: 1 < 2\n  A --> B\n"
    end

    it "marks every diagram as an image" do
      svg = engine.render("graph LR\n  A --> B\n")

      expect(svg).to include("\n role=\"img\"\n>")
    end

    it "omits ARIA references without accessibility metadata" do
      svg = engine.render("graph LR\n  A --> B\n")

      expect(svg).not_to include("aria-labelledby")
    end

    it "emits ARIA references and title/desc elements" do
      expect(engine.render(labeled_source)).to include(*labeled_markup)
    end

    it "escapes XML markup inside title and description text" do
      expect(engine.render(escaped_source)).to include(
        "<title id=\"chart-title\">A &amp; B &lt;x&gt;</title>",
        "<desc id=\"chart-desc\">1 &lt; 2</desc>",
      )
    end
  end
end
