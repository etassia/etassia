# frozen_string_literal: true

require "spec_helper"

RSpec.describe Etassia::LinkMetadata do
  describe ".parse_action" do
    let(:action) { '"https://example.com/a" "Tip" _blank' }

    it "reads a quoted URL, tooltip and target" do
      expect(described_class.parse_action(action))
        .to eq(["https://example.com/a", "Tip", "_blank"])
    end

    it "accepts href and normalises a bare origin" do
      expected = ["https://example.com/", "Tip", nil]

      expect(described_class.parse_action('href "https://example.com" "Tip"'))
        .to eq(expected)
    end

    it "returns nil for callbacks" do
      expect(described_class.parse_action("call fn()")).to be_nil
    end
  end

  describe "rendered SVG links" do
    let(:engine) { Etassia::Engine.new }
    let(:flowchart) do
      "graph LR\n  A[Node] --> B\n  " \
        "click A \"https://example.com\" \"Tip text\" _blank\n  " \
        "click B call cb()\n"
    end
    let(:class_diagram) do
      "classDiagram\n  class Shape\n  " \
        "link Shape \"https://www.github.com\" \"Tooltip\"\n"
    end
    let(:anchor) do
      '<a href="https://example.com/" title="Tip text" ' \
        'target="_blank" rel="noopener">'
    end
    let(:class_anchor) { '<a href="https://www.github.com/" title="Tooltip">' }

    it "wraps a clicked flowchart node in an anchor" do
      expect(engine.render(flowchart)).to include(anchor, "  <g id=\"node-A\">")
    end

    it "does not wrap a callback-only node" do
      expect(engine.render(flowchart)).to include("<g id=\"node-B\">")
    end

    it "wraps a linked class box in an anchor" do
      expect(engine.render(class_diagram))
        .to include(class_anchor, "  <g id=\"class-Shape\">")
    end

    it "handles click href on a class box" do
      source = "classDiagram\n  class Shape\n  " \
               "click Shape href \"https://example.com/a\"\n"

      expect(engine.render(source))
        .to include('<a href="https://example.com/a">')
    end
  end
end
