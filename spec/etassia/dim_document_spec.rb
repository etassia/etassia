# frozen_string_literal: true

require "spec_helper"
require "etassia"
require "json"
require "json_schemer"
require "pathname"

RSpec.describe Etassia::Dim do
  # The schema and example fixtures mirror etassia/docs dim/:
  # dim-0.2.schema.json, dim-0.1.schema.json, and examples/express-as-dim.json
  # + examples/flowchart-as-dim.json.
  def dim_fixture_path(name)
    File.expand_path("../fixtures/dim/#{name}", __dir__)
  end

  def dim_fixture(name)
    File.read(dim_fixture_path(name))
  end

  def dim_schema(name)
    JSONSchemer.schema(Pathname.new(dim_fixture_path(name)))
  end

  def expect_valid_against(json, schema_name)
    errors = dim_schema(schema_name).validate(JSON.parse(json)).map do |error|
      "#{error['data_pointer']}: #{error['error']}"
    end
    expect(errors).to eq([])
  end

  # Parse a JSON document through the model and return the re-emitted
  # JSON as a plain Ruby value, for semantic round-trip comparison.
  def reemitted(raw)
    JSON.parse(Etassia::Dim::Document.parse(raw).to_json)
  end

  def fixture_graph
    JSON.parse(
      Etassia::Dim::Document.parse(
        dim_fixture("express-as-dim.json"),
      ).to_json,
    ).fetch("graph")
  end

  def generic_document(dim: nil, children: [], edges: [])
    graph = Etassia::Dim::Graph.new(id: "r", children: children, edges: edges)
    attrs = { notation: "generic", graph: graph }
    attrs[:dim] = dim if dim
    Etassia::Dim::Document.new(**attrs)
  end

  # The emitter-guide worked example: one type graph drawn from an XML
  # Schema's model. New documents default to DIM 0.2.
  def person_graph_document
    Etassia::Dim::Document.new(
      notation: "xsd",
      graph: Etassia::Dim::Graph.new(
        id: "root",
        layout_options: { "elk.algorithm" => "layered",
                          "elk.direction" => "DOWN" },
        children: [
          Etassia::Dim::Node.new(
            id: "type-PersonType", width: 200, height: 110,
            content: [
              Etassia::Dim::ContentBlock.new(text: "PersonType", role: "title"),
              Etassia::Dim::ContentBlock.new(text: "name: xs:string"),
              Etassia::Dim::ContentBlock.new(text: "address: AddressType"),
            ]
          ),
          Etassia::Dim::Node.new(
            id: "type-AddressType", width: 200, height: 110,
            content: [Etassia::Dim::ContentBlock.new(text: "AddressType",
                                                     role: "title")]
          ),
        ],
        edges: [
          Etassia::Dim::Edge.new(
            id: "ref-person-address",
            sources: ["type-PersonType"], targets: ["type-AddressType"],
            style: "association",
            label: Etassia::Dim::EdgeLabel.new(text: "address")
          ),
        ],
      ),
    )
  end

  # The same worked example stamped as a DIM 0.1 document.
  def dim_01_document
    document = person_graph_document
    document.dim = "0.1"
    document
  end

  # A DIM 0.2 EXPRESS-G document built from the model classes: entity,
  # simple type with the double right rule, dashed defined type, ellipse
  # subtype constraint, thick subtype line with an open circle at the
  # subtype end, a role label at the source end above the line, and a node
  # link.
  def express_g_document
    Etassia::Dim::Document.new(
      notation: "express-g",
      title: "Complete entity level diagram of example (Page 1 of 1)",
      description: "EXPRESS-G diagram of schema example",
      graph: Etassia::Dim::Graph.new(
        id: "schema-example",
        layout_options: { "elk.algorithm" => "layered",
                          "elk.direction" => "DOWN" },
        children: express_g_nodes,
        edges: express_g_edges,
      ),
    )
  end

  def express_g_nodes
    [
      eg_node("entity-person", "person", link: eg_link("1", "person")),
      eg_node("entity-male", "male", link: eg_link("2", "male")),
      eg_node("type-STRING", "STRING", bars: "right"),
      eg_node("type-date", "date", stroke: "dashed"),
      eg_node("sc-person", "*sc_person", shape: "ellipse", width: 150),
    ]
  end

  def express_g_edges
    arrow = Etassia::Dim::EdgeEnds.new(target: "open-arrow")
    [
      eg_edge(
        "attr-first_name", "entity-person", "type-STRING",
        labels: [eg_label("first_name", "role"),
                 eg_label("S[1:1]", "cardinality", side: "below")]
      ),
      eg_edge(
        "subtype-male", "entity-person", "entity-male",
        line: "thick", labels: [eg_label("1", "branch")]
      ),
      eg_edge("repr-date", "type-date", "type-STRING"),
      eg_edge(
        "sc-super", "sc-person", "entity-person",
        line: "dashed", ends: arrow
      ),
    ]
  end

  def eg_node(id, text, shape: "rect", **attrs)
    content = [Etassia::Dim::ContentBlock.new(text: text, role: "title")]
    defaults = { shape: shape, width: 120, height: 40 }
    Etassia::Dim::Node.new(id: id, content: content, **defaults, **attrs)
  end

  def eg_edge(id, source, target, **attrs)
    defaults = { line: "solid",
                 ends: Etassia::Dim::EdgeEnds.new(target: "open-circle") }
    base = { id: id, sources: [source], targets: [target] }
    Etassia::Dim::Edge.new(**base, **defaults, **attrs)
  end

  def eg_label(text, role, side: "above")
    Etassia::Dim::Label.new(text: text, placement: "source", side: side,
                            role: role)
  end

  def eg_link(href, title = nil)
    Etassia::Dim::Link.new(href: href, title: title)
  end

  def wire
    JSON.parse(person_graph_document.to_json)
  end

  describe "the wire format" do
    it "carries the version, the notation and the graph" do
      expect(wire.values_at("dim", "notation")).to eq(["0.2", "xsd"])
    end

    it "defaults new documents to DIM 0.2 and supports 0.1 and 0.2" do
      expect([Etassia::Dim::VERSION, Etassia::Dim::SUPPORTED_VERSIONS])
        .to eq(["0.2", %w[0.1 0.2]])
    end

    it "maps the layout options to their wire name" do
      expect(wire["graph"]["layoutOptions"])
        .to include("elk.algorithm" => "layered")
    end

    it "carries content blocks with kind, text and role" do
      first = wire["graph"]["children"].first
      expect(first["content"].first)
        .to eq("kind" => "label", "text" => "PersonType", "role" => "title")
    end

    it "carries the edge intent" do
      edge = wire["graph"]["edges"].first
      expect(edge.values_at("style", "label"))
        .to eq(["association", { "text" => "address" }])
    end

    it "round-trips through parse" do
      document = person_graph_document
      parsed = Etassia::Dim::Document.parse(document.to_json)

      expect(parsed.to_json).to eq(document.to_json)
    end

    def schema_example
      <<~JSON
        {
          "dim": "0.1",
          "notation": "generic",
          "graph": {
            "id": "root",
            "layoutOptions": { "elk.algorithm": "layered",
                               "elk.direction": "RIGHT" },
            "children": [
              { "id": "n1", "width": 140, "height": 60,
                "content": [{ "kind": "label", "text": "Person",
                              "role": "title" }] }
            ],
            "edges": [
              { "id": "e1", "sources": ["n1"], "targets": ["n2"],
                "style": "reference" }
            ]
          }
        }
      JSON
    end

    it "parses the canonical schema example" do
      expect(Etassia::Dim::Document.parse(schema_example).notation)
        .to eq("generic")
    end

    it "parses a DIM 0.1 fixture unchanged" do
      raw = dim_fixture("flowchart-as-dim.json")
      expect(reemitted(raw)).to eq(JSON.parse(raw))
    end

    it "parses and round-trips the DIM 0.2 EXPRESS-G fixture" do
      raw = dim_fixture("express-as-dim.json")
      expect(reemitted(raw)).to eq(JSON.parse(raw))
    end

    it "round-trips the model-built DIM 0.2 EXPRESS-G document" do
      raw = express_g_document.to_json
      expect(reemitted(raw)).to eq(JSON.parse(raw))
    end

    it "carries the DIM 0.2 document metadata on the wire" do
      raw = express_g_document.to_json
      expect(raw).to include(
        '"title":"Complete entity level diagram of example (Page 1 of 1)"',
        '"description":"EXPRESS-G diagram of schema example"',
      )
    end

    it "keeps node formations, links and the schema divider on the wire" do
      nodes = fixture_graph["children"].to_h { |node| [node["id"], node] }
      facts = [nodes["type-hair_type"].values_at("stroke", "bars"),
               nodes["entity-person"].dig("link", "href"),
               nodes["schema-example"]["divider"]]
      expect(facts).to eq([["dashed", "right"], "1", true])
    end

    it "keeps the edge formation and labels on the wire" do
      edge = fixture_graph["edges"].find { |e| e["id"] == "attr-nickname" }
      facts = edge.values_at("line", "ends")
        .push(edge["labels"].map { |label| label["text"] })
      expect(facts).to eq(["dashed", { "target" => "open-circle" },
                           %w[nickname S[0:1]]])
    end

    def parsed_nested_graph
      raw = nested_document.to_json
      JSON.parse(Etassia::Dim::Document.parse(raw).to_json)["graph"]
    end

    it "keeps node ports, children and x/y on the wire" do
      group = parsed_nested_graph["children"].first
      facts = [group.values_at("x", "y"), group.dig("ports", 0, "id"),
               group.dig("children", 0, "id")]
      expect(facts).to eq([[0.0, 0.0], "p-out", "inner"])
    end

    it "keeps the node padding layout option on the wire" do
      group = parsed_nested_graph["children"].first
      expect(group.dig("layoutOptions", "elk.padding"))
        .to eq("[top=20,left=20,bottom=20,right=20]")
    end

    it "keeps edge layoutOptions and sections on the wire" do
      edge = parsed_nested_graph["edges"].first
      facts = [edge.dig("layoutOptions", "edge.routing"),
               edge.dig("sections", 0, "id")]
      expect(facts).to eq(["orthogonal", "s1"])
    end

    it "round-trips a nested, ported document" do
      raw = nested_document.to_json
      expect(reemitted(raw)).to eq(JSON.parse(raw))
    end

    def nested_document
      point = Etassia::Dim::Point
      Etassia::Dim::Document.new(
        notation: "generic",
        graph: Etassia::Dim::Graph.new(
          id: "root",
          children: [Etassia::Dim::Node.new(
            id: "group", x: 0, y: 0, width: 260, height: 130,
            layout_options: { "elk.padding" =>
              "[top=20,left=20,bottom=20,right=20]" },
            ports: [Etassia::Dim::Port.new(id: "p-out", x: 260, y: 65,
                                           width: 10, height: 10,
                                           side: "EAST", index: 0)],
            children: [Etassia::Dim::Node.new(id: "inner", shape: "rounded")]
          )],
          edges: [Etassia::Dim::Edge.new(
            id: "flow", sources: ["p-out"], targets: ["inner"],
            layout_options: { "edge.routing" => "orthogonal" },
            sections: [Etassia::Dim::Section.new(
              id: "s1",
              start_point: point.new(x: 0, y: 0),
              end_point: point.new(x: 10, y: 10),
              bend_points: [point.new(x: 5, y: 5)],
            )]
          )],
        ),
      )
    end
  end

  describe "DIM 0.2 schema conformance" do
    it "validates a model-built DIM 0.2 document against the 0.2 schema" do
      expect_valid_against(express_g_document.to_json,
                           "dim-0.2.schema.json")
    end

    it "validates a model-built DIM 0.1 document against the 0.1 schema" do
      expect_valid_against(dim_01_document.to_json, "dim-0.1.schema.json")
    end

    it "validates a DIM 0.1 document against the 0.2 schema too" do
      expect_valid_against(dim_01_document.to_json, "dim-0.2.schema.json")
    end

    it "validates the shipped DIM 0.2 fixture against the 0.2 schema" do
      expect_valid_against(dim_fixture("express-as-dim.json"),
                           "dim-0.2.schema.json")
    end

    it "validates the 0.2 schema rejects a 0.2 member under a 0.1 stamp" do
      doc = { "dim" => "0.1", "notation" => "generic",
              "graph" => { "id" => "r",
                           "children" => [{ "id" => "a",
                                            "shape" => "ellipse" }] } }

      expect(dim_schema("dim-0.2.schema.json").valid?(doc)).to be(false)
    end
  end

  describe "the DIM 0.2 vocabulary" do
    def node(**attrs)
      Etassia::Dim::Node.new(id: "n", **attrs)
    end

    def edge(**attrs)
      Etassia::Dim::Edge.new(id: "e", sources: ["a"], targets: ["b"], **attrs)
    end

    def node_formation_values
      [
        *Etassia::Dim::NODE_SHAPES.map { |v| { shape: v } },
        *Etassia::Dim::NODE_STROKES.map { |v| { stroke: v } },
        *Etassia::Dim::NODE_BARS.map { |v| { bars: v } },
        *Etassia::Dim::NODE_FRAMES.map { |v| { frame: v } },
        { divider: true }, { divider: false }
      ]
    end

    def edge_formation_values
      [
        *Etassia::Dim::LINE_STYLES.map { |v| { line: v } },
        *Etassia::Dim::END_GLYPHS.map do |v|
          { ends: Etassia::Dim::EdgeEnds.new(source: v, target: v) }
        end,
      ]
    end

    def label_position_values
      [
        *Etassia::Dim::LABEL_PLACEMENTS.map do |v|
          Etassia::Dim::Label.new(text: "x", placement: v)
        end,
        Etassia::Dim::Label.new(text: "x", placement: 0),
        Etassia::Dim::Label.new(text: "x", placement: 0.5),
        Etassia::Dim::Label.new(text: "x", placement: 1),
        *Etassia::Dim::LABEL_SIDES.map do |v|
          Etassia::Dim::Label.new(text: "x", side: v)
        end,
      ]
    end

    it "accepts every node formation enum value" do
      expect { node_formation_values.each { |attrs| node(**attrs).validate! } }
        .not_to raise_error
    end

    it "accepts every edge formation enum value" do
      expect { edge_formation_values.each { |attrs| edge(**attrs).validate! } }
        .not_to raise_error
    end

    it "accepts every label placement and side value" do
      expect { label_position_values.each(&:validate!) }.not_to raise_error
    end

    it "rejects an unknown node shape" do
      expect { node(shape: "triangle").validate! }
        .to raise_error(Etassia::Dim::Error, /node shape/)
    end

    it "rejects an unknown node stroke" do
      expect { node(stroke: "dotted").validate! }
        .to raise_error(Etassia::Dim::Error, /node stroke/)
    end

    it "rejects an unknown node bars value" do
      expect { node(bars: "both").validate! }
        .to raise_error(Etassia::Dim::Error, /node bars/)
    end

    it "rejects an unknown node frame value" do
      expect { node(frame: "double").validate! }
        .to raise_error(Etassia::Dim::Error, /node frame/)
    end

    it "rejects an unknown edge line value" do
      expect { edge(line: "dotted").validate! }
        .to raise_error(Etassia::Dim::Error, /edge line/)
    end

    it "rejects an unknown edge end glyph" do
      ends = Etassia::Dim::EdgeEnds.new(target: "arrow")

      expect { ends.validate! }
        .to raise_error(Etassia::Dim::Error, /edge end target/)
    end

    it "rejects an unknown label side" do
      label = Etassia::Dim::Label.new(text: "x", side: "top")

      expect { label.validate! }
        .to raise_error(Etassia::Dim::Error, /label side/)
    end

    it "rejects an unknown label placement name" do
      label = Etassia::Dim::Label.new(text: "x", placement: "end")

      expect { label.validate! }
        .to raise_error(Etassia::Dim::Error, /label placement/)
    end

    it "rejects an out-of-range numeric label placement" do
      expect { Etassia::Dim::Label.new(text: "x", placement: 1.5).validate! }
        .to raise_error(Etassia::Dim::Error, /label placement/)
    end

    it "rejects a negative label width" do
      label = Etassia::Dim::Label.new(text: "x", width: -1)

      expect { label.validate! }
        .to raise_error(Etassia::Dim::Error, /label width/)
    end

    it "rejects a label without text" do
      expect { Etassia::Dim::Label.new(text: "").validate! }
        .to raise_error(Etassia::Dim::Error, /label text/)
    end

    it "rejects a link without href" do
      expect { Etassia::Dim::Link.new(title: "x").validate! }
        .to raise_error(Etassia::Dim::Error, /link href/)
    end

    it "rejects a port without id" do
      expect { Etassia::Dim::Port.new(x: 1).validate! }
        .to raise_error(Etassia::Dim::Error, /port id/)
    end

    it "rejects an unknown port side" do
      port = Etassia::Dim::Port.new(id: "p", side: "UP")

      expect { port.validate! }
        .to raise_error(Etassia::Dim::Error, /port side/)
    end

    it "rejects an unknown node layout option value" do
      expect { node(layout_options: { "elk.padding" => 7 }).validate! }
        .to raise_error(Etassia::Dim::Error, /layout option/)
    end

    it "rejects an unknown edge layout option value" do
      expect { edge(layout_options: { "edge.routing" => 7 }).validate! }
        .to raise_error(Etassia::Dim::Error, /layout option/)
    end

    it "cascades validation from the document into the graph" do
      doc = generic_document(
        children: [Etassia::Dim::Node.new(id: "a", shape: "triangle")],
      )
      expect { doc.validate! }
        .to raise_error(Etassia::Dim::Error, /node shape/)
    end
  end

  describe "the validation surface" do
    it "rejects a foreign version with UnsupportedError" do
      document = person_graph_document
      document.dim = "9.9"

      expect { document.validate! }
        .to raise_error(Etassia::Dim::UnsupportedError, /9\.9/)
    end

    it "rejects a notation outside the registry shape" do
      document = person_graph_document
      document.notation = "XML Schema"

      expect { document.validate! }.to raise_error(Etassia::Dim::Error,
                                                   /notation/)
    end

    it "rejects an unknown edge style" do
      edge = Etassia::Dim::Edge.new(id: "e", sources: ["a"], targets: ["b"],
                                    style: "arrow")

      expect { edge.validate! }.to raise_error(Etassia::Dim::Error,
                                               /edge style/)
    end

    it "rejects an unknown content role" do
      block = Etassia::Dim::ContentBlock.new(text: "x", role: "heading")

      expect { block.validate! }.to raise_error(Etassia::Dim::Error,
                                                /content role/)
    end

    it "rejects an edge without endpoints" do
      edge = Etassia::Dim::Edge.new(id: "e", sources: [], targets: ["b"])

      expect { edge.validate! }.to raise_error(Etassia::Dim::Error,
                                               /at least one source/)
    end

    it "rejects a non-string layout option value" do
      graph = Etassia::Dim::Graph.new(id: "root",
                                      layout_options: { "elk.algorithm" => 7 })

      expect { graph.validate! }.to raise_error(Etassia::Dim::Error,
                                                /layout option/)
    end

    it "reports a foreign version at parse before anything else" do
      json = '{"dim": "0.3", "notation": "x", "graph": {"id": "r"}}'

      expect { Etassia::Dim::Document.parse(json) }
        .to raise_error(Etassia::Dim::UnsupportedError)
    end

    it "rejects a DIM 0.2 node member in a parsed 0.1 document" do
      json = '{"dim":"0.1","notation":"generic","graph":{"id":"r",' \
             '"children":[{"id":"a","shape":"ellipse"}]}}'

      expect { Etassia::Dim::Document.parse(json) }
        .to raise_error(Etassia::Dim::Error, /unknown field.*shape/)
    end

    it "rejects a DIM 0.2 document title in a parsed 0.1 document" do
      json = '{"dim":"0.1","notation":"generic","title":"T",' \
             '"graph":{"id":"r"}}'

      expect { Etassia::Dim::Document.parse(json) }
        .to raise_error(Etassia::Dim::Error, /unknown field.*title/)
    end

    it "rejects a DIM 0.2 node member in a built 0.1 document" do
      node = Etassia::Dim::Node.new(id: "a", shape: "ellipse")
      doc = generic_document(dim: "0.1", children: [node])
      expect { doc.validate! }
        .to raise_error(Etassia::Dim::Error, /DIM 0\.2/)
    end

    it "rejects a DIM 0.2 edge member in a built 0.1 document" do
      edge = Etassia::Dim::Edge.new(id: "e", sources: ["a"], targets: ["b"],
                                    line: "dashed")
      doc = generic_document(dim: "0.1", edges: [edge])
      expect { doc.validate! }
        .to raise_error(Etassia::Dim::Error, /edge "e" uses DIM 0\.2/)
    end

    it "rejects an unknown document member at parse" do
      json = '{"dim":"0.2","notation":"generic","extra":1,' \
             '"graph":{"id":"r"}}'

      expect { Etassia::Dim::Document.parse(json) }
        .to raise_error(Etassia::Dim::Error, /unknown field.*extra/)
    end

    it "rejects an unknown node member at parse" do
      json = '{"dim":"0.2","notation":"generic","graph":{"id":"r",' \
             '"children":[{"id":"a","colour":"red"}]}}'

      expect { Etassia::Dim::Document.parse(json) }
        .to raise_error(Etassia::Dim::Error, /node "a".*unknown field.*colour/)
    end

    it "rejects an unknown edge member at parse" do
      json = '{"dim":"0.2","notation":"generic","graph":{"id":"r",' \
             '"edges":[{"id":"e","sources":["a"],"targets":["b"],' \
             '"dash":"yes"}]}}'

      expect { Etassia::Dim::Document.parse(json) }
        .to raise_error(Etassia::Dim::Error, /edge "e".*unknown field.*dash/)
    end

    it "rejects an unknown label member at parse" do
      json = '{"dim":"0.2","notation":"generic","graph":{"id":"r",' \
             '"edges":[{"id":"e","sources":["a"],"targets":["b"],' \
             '"labels":[{"text":"x","colour":"red"}]}]}}'

      expect { Etassia::Dim::Document.parse(json) }
        .to raise_error(Etassia::Dim::Error, /edge label.*unknown field/)
    end

    it "rejects an unknown port member at parse" do
      json = '{"dim":"0.2","notation":"generic","graph":{"id":"r",' \
             '"children":[{"id":"a","ports":[{"id":"p","shape":"round"}]}]}}'

      expect { Etassia::Dim::Document.parse(json) }
        .to raise_error(Etassia::Dim::Error, /port.*unknown field.*shape/)
    end

    def dim_01_drift_json
      '{"dim":"0.1","notation":"generic","graph":{"id":"r",' \
        '"layoutOptions":{"elk.algorithm":"layered"},' \
        '"children":[{"id":"a","ports":[{"id":"p","x":0,"y":0,' \
        '"side":"EAST","index":0}],' \
        '"layoutOptions":{"elk.padding":"[top=10]"}}],' \
        '"edges":[{"id":"e","sources":["p"],"targets":["a"],' \
        '"layoutOptions":{"edge.routing":"orthogonal"}}]}}'
    end

    it "accepts DIM 0.1 ports and layoutOptions (drift fix)" do
      json = dim_01_drift_json
      expect(reemitted(json)).to eq(JSON.parse(json))
    end

    def validation_message
      yield
      nil
    rescue Etassia::Dim::Error => e
      e.message
    end

    it "rejects an invalid content block kind" do
      block = Etassia::Dim::ContentBlock.new(kind: "figure", text: "x")
      expect(validation_message { block.validate! }).to include("kind")
    end

    it "rejects an empty content block text" do
      block = Etassia::Dim::ContentBlock.new(text: "")
      expect(validation_message { block.validate! }).to include("text")
    end

    it "rejects a non-numeric point" do
      point = Etassia::Dim::Point.new(x: nil, y: 1)
      expect(validation_message { point.validate! })
        .to include("numeric x and y")
    end

    it "rejects an edge section without points" do
      section = Etassia::Dim::Section.new(id: "s")
      expect(validation_message { section.validate! })
        .to include("needs startPoint and endPoint")
    end

    it "accepts a complete edge section" do
      point = Etassia::Dim::Point.new(x: 0, y: 0)
      section = Etassia::Dim::Section.new(id: "s", start_point: point,
                                          end_point: point)
      expect { section.validate! }.not_to raise_error
    end

    it "rejects an empty edge label" do
      label = Etassia::Dim::EdgeLabel.new(text: "")
      expect(validation_message { label.validate! }).to include("edge label")
    end

    it "rejects an edge without a target" do
      edge = Etassia::Dim::Edge.new(id: "e", sources: ["a"], targets: [])
      expect(validation_message { edge.validate! }).to include("at least one")
    end

    it "rejects an empty link" do
      link = Etassia::Dim::Link.new(href: "")
      expect(validation_message { link.validate! }).to include("link href")
    end

    it "rejects an unknown edge end" do
      ends = Etassia::Dim::EdgeEnds.new(source: "star")
      expect(validation_message { ends.validate! })
        .to include("edge end source")
    end

    it "reports a non-object document as unsupported" do
      expect { Etassia::Dim::Document.parse("[]") }
        .to raise_error(Etassia::Dim::UnsupportedError, /DIM version nil/)
    end

    def non_object_members_json
      '{"dim":"0.2","notation":"generic","graph":{"id":"r",' \
        '"children":[1,null,{"id":"a","content":[2,null],' \
        '"children":[3,null],"ports":[4,null]}],' \
        '"edges":[1,null,{"id":"e","sources":["a"],"targets":["b"],' \
        '"labels":[2,null],"sections":[3,null]}]}}'
    end

    it "skips non-object members while guarding nested fields" do
      expect { Etassia::Dim::Document.parse(non_object_members_json) }
        .to raise_error(StandardError)
    end
  end

  describe "rendering" do
    def load_native
      require "etassia/native"
    rescue LoadError
      nil
    end

    def native_ready?
      defined?(Etassia::Native) && Etassia::Native.available?
    end

    # Whether the installed native engine speaks DIM 0.2. A probe document
    # that is valid in both versions distinguishes an old engine (which
    # rejects the 0.2 version stamp with Unsupported) from a 0.2 engine.
    def dim_02_native?
      Etassia::Native.render_dim(
        '{"dim":"0.2","notation":"generic","graph":{"id":"r",' \
        '"children":[{"id":"a","width":40,"height":20,' \
        '"content":[{"kind":"label","text":"probe","role":"title"}]}]}}',
      )
      true
    rescue Etassia::Native::RenderError => e
      return false if e.error_class == "Unsupported"

      raise
    end

    it "asks for the native engine when it is absent" do
      load_native
      skip "the native library is installed here" if Etassia::Native.available?

      expect { person_graph_document.render }
        .to raise_error(Etassia::Dim::Error, /native engine/)
    end

    def require_native!(dim02: false)
      load_native
      skip "the native library is not installed" unless native_ready?
      return unless dim02

      skip "the installed native library predates DIM 0.2" unless
        dim_02_native?
    end

    def render_fixture(name)
      document = Etassia::Dim::Document.parse(dim_fixture(name))
      Etassia::Native.render_dim(document.to_json)
    end

    it "renders a DIM 0.1 document through the native engine when available" do
      require_native!
      expect(dim_01_document.render).to include("PersonType")
    end

    it "renders the model-built DIM 0.2 EXPRESS-G document when available" do
      require_native!(dim02: true)
      svg = Etassia::Native.render_dim(express_g_document.to_json)
      expect(svg).to include("person")
    end

    it "renders the parsed DIM 0.2 EXPRESS-G fixture through render_dim" do
      require_native!(dim02: true)
      expect(render_fixture("express-as-dim.json")).to include("STRING")
    end

    it "round-trips the DIM 0.1 fixture through render_dim" do
      require_native!
      expect(render_fixture("flowchart-as-dim.json")).to include("Decision")
    end
  end
end
