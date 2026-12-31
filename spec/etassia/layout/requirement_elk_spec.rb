# frozen_string_literal: true

require "digest"
require "spec_helper"

RSpec.describe Etassia::Layout::Requirement do
  let(:source) do
    <<~MERMAID
      requirementDiagram
        requirement r {
          id: R1
          text: Keep data
          risk: high
          verifymethod: test
        }
        element e {
          type: service
          docref: A1
        }
        e - satisfies -> r
    MERMAID
  end
  let(:diagram) { Etassia::Parser::Requirement.new.parse(source) }
  let(:layout) do
    described_class.new.tap { |instance| instance.placement = :elk }
  end
  let(:scene) { layout.call(diagram) }

  it "renders Requirement through the explicit ELK engine" do
    svg = Etassia.render(source, layout_engine: :elk)

    expect(svg).to include("<svg", "&lt;&lt;satisfies&gt;&gt;")
  end

  it "uses ELK node placement and routed sections in the typed Scene" do
    nodes = scene.children.to_h { |node| [node.id, node] }
    edge = scene.edges.fetch(0)

    expect([nodes.fetch("e").y < nodes.fetch("r").y, edge.path.include?(" L ")])
      .to eq([true, true])
  end

  it "keeps the default Requirement rendering byte-identical" do
    digest = Digest::SHA256.hexdigest(Etassia.render(source))

    expected = "5eaf6202154358f1fc75348fefe5475d" \
               "ad7e0b8acab5f76cd6d19cad1dabc118"
    expect(digest).to eq(expected)
  end
end
