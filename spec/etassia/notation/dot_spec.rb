# frozen_string_literal: true

# rubocop:disable Layout/LineLength, Metrics, RSpec/ExampleLength, RSpec/MultipleExpectations, RSpec/NoExpectationExample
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

  it "renders subgraph clusters as flowchart subgraphs" do
    dot = "digraph G {
  subgraph cluster_0 { label=\"Group\"; A -> B; }
}
"

    out = described_class::Translator.new(dot).translate
    expect(out).to include("subgraph cluster_0[Group]", "end")
    expect(Etassia.render(dot)).to include("<svg", "A", "B", "Group")
  end

  it "accepts nested subgraphs" do
    dot = "digraph G {
  subgraph cluster_outer { label=\"Outer\";
    subgraph cluster_inner { label=\"Inner\"; A -> B; }
    B -> C;
  }
}"

    out = described_class::Translator.new(dot).translate
    expect(out).to include("subgraph cluster_outer[Outer]",
                           "subgraph cluster_inner[Inner]")
    expect(Etassia.render(dot)).to include("<svg", "Outer", "Inner", "A", "C")
  end

  it "turns HTML table labels into line-separated text with entities decoded" do
    dot = <<~DOT
      digraph G {
        Entity [label=<
          <TABLE>
            <TR><TD><B>Entity</B></TD></TR>
            <TR><TD>+id : Identifier&#91;1&#93;</TD></TR>
          </TABLE>
        >];
      }
    DOT
    out = described_class::Translator.new(dot).translate
    expect(out).to include('Entity["Entity<br/>+id : Identifier[1]"]')
  end

  it "combines head, center and tail edge labels in route order" do
    dot = <<~DOT
      digraph G {
        A:out -> B:in [label="links", taillabel="1", headlabel="*"];
        A -> B [taillabel="tail only"];
        B -> A [headlabel="head only"];
      }
    DOT
    out = described_class::Translator.new(dot).translate
    expect(out).to include("A -->|1<br/>links<br/>*| B")
    expect(out).to include("A -->|tail only| B")
    expect(out).to include("B -->|head only| A")
  end

  def translate_error(source, message)
    expect { described_class::Translator.new(source).translate }
      .to raise_error(Etassia::Parser::ParseError, message)
  end

  it "handles strict, quoted names and non-string claims" do
    expect(described_class.claims?('strict graph "N" { A -- B }')).to be(true)
    expect([described_class.claims?(nil), described_class.claims?(1)]).to eq([false, false])
    expect { described_class.parse("nope") }.to raise_error(Etassia::Engine::DiagramTypeError)
  end

  it "handles shapes, directions, ranks and defaults" do
    dot = <<~DOT
      digraph G {
        rankdir=TB;
        graph [rankdir=RL];
        node [shape=circle];
        A [shape=ellipse]; B [shape=oval]; C [shape=rounded];
        D [shape=stadium]; E [shape=roundrectangle]; F [shape=weird];
        A -> B;
      }
    DOT
    out = described_class::Translator.new(dot).translate
    expect(out).to include("flowchart RL", 'A(("A"))', 'F["F"]')
  end

  it "handles quoted ids, escapes, ports and label quotes" do
    dot = "digraph G {\n  \"A\\\"B\":p1 -> n.1 [label=\"say \\\"hi\\\"\"];\n}"
    out = described_class::Translator.new(dot).translate
    expect(out).to include("&quot;")
  end

  it "handles HTML entities and bare attribute values" do
    dot = "digraph G {\n  A [label=<x &lt;y&gt; &amp; &quot;z&quot;>, color=red];\n}"
    out = described_class::Translator.new(dot).translate
    expect(out).to include("x <y> & &quot;z&quot;")
  end

  it "handles assignments, defaults, empty attrs and spaced attrs" do
    dot = "digraph G { x = y; edge [color=red]; A []; B [label = \"v\" color=red]; }"
    out = described_class::Translator.new(dot).translate
    expect(out).to include('A["A"]', 'B["v"]')
  end

  it "raises on malformed DOT syntax" do
    translate_error("nope { }", /expected a digraph/)
    translate_error("digraph G {", /missing closing brace/)
    translate_error("digraph G { } trailing", /trailing text/)
    translate_error("digraph G { A /* x }", /unterminated comment/)
    translate_error("digraph G { \"x }", /unterminated string/)
    translate_error("digraph G { A ] }", /unmatched \]/)
    translate_error("digraph G { A } }", /unexpected }/)
    translate_error("digraph G { A [label=x }", /unterminated attribute list/)
    translate_error("digraph G { [] }", /empty statement/)
    translate_error("digraph G { A B }", /invalid node id/)
    translate_error("digraph G { -> A }", /invalid edge endpoint/)
    translate_error("digraph G { A -> }", /missing node id/)
    translate_error("digraph G { A [=x] }", /invalid attribute/)
    translate_error("digraph G { A [label=<b] }", /unterminated HTML label/)
    translate_error("digraph G { A [label=x] tail }", /trailing text after attributes/)
  end

  it "raises on invalid node ids and malformed ids" do
    translate_error("digraph G { @ }", /invalid node id/)
    translate_error("digraph G { A -> @ }", /invalid node id/)
    translate_error("digraph G { A -> \"bad\"x }", /malformed quoted node id/)
  end

  it "avoids generated id collisions and supports escapes" do
    dot = "digraph G { node1 -> node2 -> \"c d\"; \"e\\\"f\" -> A; }"
    out = described_class::Translator.new(dot).translate
    expect(out).to include("node3", '["c d"]')
  end

  it "handles valueless attrs, trailing commas and graph TB defaults" do
    dot = "digraph G { graph [rankdir=TB]; A [label]; B [label=x, ]; " \
          "C [label x=y]; }"
    out = described_class::Translator.new(dot).translate
    expect(out).to include("flowchart TD", 'B["x"]')
  end
end
# rubocop:enable Layout/LineLength, Metrics, RSpec/ExampleLength, RSpec/MultipleExpectations, RSpec/NoExpectationExample
