# frozen_string_literal: true

require "spec_helper"

RSpec.describe Etassia::Notation::Dot do
  let(:source) do
    <<~DOT
      digraph G {
        rankdir=LR;
        node [shape=box];
        A [label="Start"];
        B [label="End", shape=diamond];
        A -> B [label="go"];
      }
    DOT
  end

  let(:undirected) do
    <<~DOT
      graph G {
        // a comment
        /* block */
        "first node" -- B [label="link"];
      }
    DOT
  end

  let(:html_dot) do
    "digraph G {\n  A [label=<Hello <B>World</B>>];\n  " \
      "\"B node\":p1 -> A;\n}\n"
  end

  it "claims digraph sources with a body" do
    expect([described_class.claims?(source),
            described_class.claims?("graph TD\n  A --> B")]).to eq([true,
                                                                    false])
  end

  it "translates the common DOT subset to a flowchart" do
    expect(Etassia::Notation::Dot::Translator.new(source).translate).to eq(
      "flowchart LR\n  A[\"Start\"]\n  B{\"End\"}\n  A -->|go| B",
    )
  end

  it "renders DOT source to SVG through the flowchart engine" do
    expect(Etassia.render(source)).to include("<svg", "Start", "End")
  end

  it "supports undirected edges, comments and quoted node ids" do
    expect(Etassia.render(undirected)).to include("<svg", "first node")
  end

  it "supports HTML-like labels and node ports" do
    expect(Etassia.render(html_dot)).to include("<svg", "Hello World", "B node")
  end

  it "accepts a rank=same block statement" do
    dot = "digraph G {\n  { rank=same; A; B; }\n  A -> B;\n}\n"

    expect(Etassia.render(dot)).to include("<svg", "A", "B")
  end

  it "flattens simple subgraph clusters" do
    dot = "digraph G {
  subgraph cluster_0 { label=\"Group\"; A -> B; }
}
"

    expect(Etassia.render(dot)).to include("<svg", "A", "B")
  end

  it "rejects nested subgraphs" do
    dot = "digraph G { subgraph S { subgraph T { A -> B } } }"

    expect { Etassia.render(dot) }.to raise_error(Etassia::Parser::ParseError)
  end
end
