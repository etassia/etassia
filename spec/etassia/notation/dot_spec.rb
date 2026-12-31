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

  it "rejects unsupported subgraphs" do
    expect { Etassia.render("digraph G { subgraph S { A -> B } }") }
      .to raise_error(Etassia::Parser::ParseError)
  end
end
