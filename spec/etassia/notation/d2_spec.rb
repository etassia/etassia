# frozen_string_literal: true

# rubocop:disable Layout/LineLength, Metrics, RSpec/ExampleLength, RSpec/MultipleExpectations
require "spec_helper"

RSpec.describe Etassia::Notation::D2 do
  let(:sample) do
    <<~D2
      direction: right

      classes: {
        focal: {
          style.fill: "#fdf1ed"
          style.stroke: "#bf4520"
        }
      }

      user: "Shopper" {shape: person}

      core: "Core platform" {
        gateway: "API gateway"
        orders: "Order service" {class: focal}
        orders_db: "Orders DB" {shape: cylinder}

        gateway -> orders: "POST /orders"
        orders -> orders_db: "write"
      }

      user -> core.gateway: "HTTPS"
    D2
  end

  let(:mermaid_fragments) do
    [
      "flowchart TD\n  A --> B",
      "A -->|label text| B\nA -- label text --> B",
      "source - relationship_type -> target",
      "bit_start-bit_end: \"Field Label\"",
    ].freeze
  end

  it "claims D2 sources and rejects Mermaid sources" do
    flags = [sample, nil, *mermaid_fragments].map do |src|
      described_class.claims?(src)
    end
    expect(flags).to eq([true, false, false, false, false, false])
  end

  it "claims a quoted key block with a label" do
    source = '"api.v2": "API v2" {shape: cylinder}'
    expect(described_class.claims?(source)).to be(true)
  end

  it "translates shapes, containers, edges and styles to a flowchart" do
    out = described_class::Translator.new(sample).translate

    expect(out).to start_with("flowchart LR")
    expect(out).to include('user(["Shopper"])')
    expect(out).to include("subgraph core[Core platform]")
    expect(out).to include('core_orders_db[("Orders DB")]')
    expect(out).to include("core_gateway -->|POST /orders| core_orders")
    expect(out).to include("user -->|HTTPS| core_gateway")
    expect(out).to include("style core_orders fill:#fdf1ed,stroke:#bf4520")
  end

  it "renders D2 source to SVG through the flowchart engine" do
    svg = Etassia.render(sample, notation: :d2)

    expect(svg).to include("<svg", "Shopper", "Core platform", "API gateway")
  end

  it "supports quoted keys with dots, shapes and edge operators" do
    source = <<~D2
      "api.v2": "API v2" {shape: cylinder}
      db: "Database" {shape: cylinder}
      a: {shape: diamond}
      b: {shape: circle}
      "api.v2" -> db: queries
      a <-> b
      b -- db
    D2
    out = described_class::Translator.new(source).translate

    expect(out).to include('api_v2[("API v2")]')
    expect(out).to include('a{"a"}')
    expect(out).to include('b(("b"))')
    expect(out).to include("api_v2 -->|queries| db")
    expect(out).to include("a <--> b")
    expect(out).to include("b --- db")
  end

  it "renders SQL table fields as label lines" do
    source = <<~D2
      users: {
        shape: sql_table
        id: int
        name: varchar
      }
    D2
    out = described_class::Translator.new(source).translate

    expect(out).to include('users["users<br/>id int<br/>name varchar"]')
  end

  it "renders a sequence layout as a Mermaid sequence diagram" do
    source = <<~D2
      layout: sequence
      Alice: "Alice"
      Bob: "Bob"
      Alice -> Bob: Hello
      Bob -> Alice: Hi
    D2
    out = described_class::Translator.new(source).translate
    svg = Etassia.render(source, notation: :d2)

    expect(out).to start_with("sequenceDiagram\nautonumber")
    expect(out).to include("Alice->>Bob: Hello", "Bob->>Alice: Hi")
    expect(svg).to include("<svg", "Alice", "Bob", "Hello")
  end

  it "carries d2-config title and description into accessible metadata" do
    source = <<~D2
      vars: {
        d2-config: {
          title: "Checkout flow"
          description: "A shopper pays."
        }
      }
      a: "A"
      b: "B"
      a -> b
    D2
    out = described_class::Translator.new(source).translate
    svg = Etassia.render(source, notation: :d2)

    expect(out).to include("accTitle: Checkout flow", "accDescr: A shopper pays.")
    expect(svg).to include("Checkout flow", "A shopper pays.")
  end

  it "resolves parent references and dotted targets" do
    source = <<~D2
      outer: {
        inner: "Inner"
        a: "A"
        a -> inner: inside
      }
      client: "Client"
      client -> outer.inner: outside
    D2
    out = described_class::Translator.new(source).translate

    expect(out).to include("outer_a -->|inside| outer_inner")
    expect(out).to include("client -->|outside| outer_inner")
  end

  it "raises DiagramTypeError for a non-D2 source" do
    expect { described_class.parse("flowchart TD\n  A --> B") }
      .to raise_error(Etassia::Engine::DiagramTypeError)
  end

  describe "translator coverage" do
    def translate(source)
      described_class::Translator.new(source).translate
    end

    it "returns false from claims? when conversion raises" do
      broken = Class.new(String) do
        def b
          raise "boom"
        end
      end.new("direction: right")

      expect(described_class.claims?(broken)).to be(false)
    end

    it "raises ParseError for malformed D2 input" do
      [
        "a: {\n",
        "direction: right\n: nope",
        "direction: right\na: \"unterminated",
        "direction: right\na: |unterminated",
        "direction: right\na ->",
        "direction: right\na: { style: { fill: red }",
        "direction: right\na: { style: { : red } }\na -> b\n",
        "direction: right\na -> b: { : red }\n",
        "direction: right\na -> b: { style: { : red } }\n",
        "direction: right\nvars: { : x }\na -> b\n",
        "direction: right\nvars: { x: { : y } }\na -> b\n",
        "direction: right\nclasses: { : x }\na -> b\n",
        "direction: right\nclasses: { a: { : x } }\na -> b\n",
        "direction: right\nvars: { x:",
        "direction: right\nvars: { x: { y:",
        "direction: right\nclasses: { x:",
        "direction: right\nclasses: { foo: { style:",
        "direction: right\na -> b: { style:",
      ].each do |source|
        expect { translate(source) }
          .to raise_error(Etassia::Parser::ParseError)
      end
    end

    it "tokenizes escapes, single quotes and block strings" do
      source = <<~'D2'
        direction: right
        a: "line\n\ttab\r \"quoted\" \\ \q"
        b: 'single'
        c: |md
          block line
        |
        a -> b -> c
      D2
      out = translate(source)

      expect(out).to include("line<br/>", "tab", "quoted", "single", "block line")
    end

    it "parses blocks, ignored lines and glob statements" do
      sources = [
        "direction: right\n(foo)\na { shape: circle }\nb: \"B\" {\n  c: \"C\"\n}\na -> b\n",
        "direction: right\nd trailing words\ne trailing { nested: 1 }\na -> b\n",
        "direction: right\n*.style.fill: red\n*.{style.stroke: blue; style.fill: red}\na -> b\n",
        "direction: right\n*}\na -> b\n",
        "direction: right\n*",
        "direction: right\n*; a -> b\n",
        "direction: right\n?missing: x\n&also: y\na -> b\n",
        "direction: right\n# note\na -> b\n",
        "direction: right\na: foo \"bar\"\nb: [x { y } z]\na -> b\n",
      ]
      sources.each do |source|
        expect { translate(source) }.not_to raise_error
      end
      out = translate(sources.first)

      expect(out).to include('a(("a"))', "subgraph b[B]", "b_c")
    end

    it "translates all edge operators, chains and edge property blocks" do
      source = <<~D2
        direction: right
        a -> b
        b <- c
        c <-> d
        d -- e
        e -* f
        f *- g
        a -> b -> c: chained
        g -> a: "go" {
          style.stroke: red
          style: {
            fill: blue
          }
          note: ignored
        }
      D2
      out = translate(source)

      expect(out).to include("a --> b", "c --> b", "c <--> d", "d --- e")
      expect(out).to include("e --> f", "f --> g", "b -->|chained| c", "g -->|go| a")
    end

    it "applies vars, classes, styles and reserved properties" do
      source = <<~D2
        direction: right
        vars.theme: dark
        vars.nested: {
          key: "V"
        }
        vars: {
          title: "Title"
          description: "Desc"
          inner: {
            sub: {
              deep: "D"
            }
          }
        }
        classes.foo.style: {
          fill: red
        }
        classes.qux.extra: { ignored: yes }
        classes.foo.label: "Foo label"
        classes.foo.shape: circle
        classes.foo.style.fill: blue
        classes: {
          named: "Named label"
          block: {
            shape: hexagon
            style: {
              fill: "#fff"
            }
            unknown: thing
          }
        }
        f: {class: foo}
        a: {
          label: "Alpha"
          shape: text
          direction: down
          class: [block, named]
          layout: dagre
          grid-rows: 2
          icon: "i.png"
          width: 10
          style: {
            fill: "rgb(1,2,3)"
            stroke: "not a color"
          }
        }
        b: "B" { shape: bogus; style.fill: "#123456" }
        t: { shape: text }
        a -> b
      D2
      out = translate(source)

      expect(out).to include("accTitle: Title", "accDescr: Desc", "Foo label")
      expect(out).to include("fill:none", "stroke:none")
      expect(out).to include("style f fill:blue", "style t fill:none,stroke:none")
      expect(out).to include("style a fill:rgb(1,2,3),stroke:none", "style b fill:#123456")
    end

    it "accepts CSS color functions and strict hex paints" do
      source = <<~D2
        direction: right
        a: "A" { style.fill: "rgb(1, 2, 3)" }
        b: "B" { style.fill: "rgba(1,2,3,0.5)" }
        c: "C" { style.fill: "hsl(120, 50%, 50%)" }
        d: "D" { style.fill: "hsla(120,50%,50%,0.5)" }
        e: "E" { style.fill: "#abcd" }
        f: "F" { style.fill: "#12345678" }
        g: "G" { style.fill: "#12345" }
        h: "H" { style.fill: "rgb(1;2)" }
        i: "I" { style.fill: "rgb(1,2,3) bad" }
      D2
      out = translate(source)

      expect(out).to include("style a fill:rgb(1, 2, 3)")
      expect(out).to include("style b fill:rgba(1,2,3,0.5)")
      expect(out).to include("style c fill:hsl(120, 50%, 50%)")
      expect(out).to include("style d fill:hsla(120,50%,50%,0.5)")
      expect(out).to include("style e fill:#abcd", "style f fill:#12345678")
      expect(out).not_to include("style g", "style h", "style i")
    end

    it "deduplicates identifiers and resolves parent references" do
      source = <<~D2
        direction: right
        "a b": "One"
        a_b: "Two"
        "1x": "Number"
        "": "Empty"
        outer: {
          _: "Root label"
          direction: down
          inner: "Inner"
          _ -> inner: from parent
          level: {
            x: "X"
            x -> nope: missing
          }
        }
        client -> outer.inner: outside
        client -> outer.fresh: creates
      D2
      out = translate(source)

      expect(out).to include('a_b["One"]', 'a_b_2["Two"]', 'n_1x["Number"]', 'n_["Empty"]')
      expect(out).to include("direction TB", "client -->|outside| outer_inner")
    end

    it "renders every shape syntax and paint validation branch" do
      source = <<~D2
        direction: right
        r: { shape: package }
        c: { shape: circle }
        d: { shape: diamond }
        y: { shape: cylinder }
        s: { shape: person }
        h: { shape: hexagon }
        p: { shape: parallelogram }
        q: { shape: queue }
        u: { shape: "unknown-shape" }
        v1: "V1" { style.fill: "#abc" }
        v2: "V2" { style.fill: "rgba(1,2,3,0.5)" }
        v3: "V3" { style.fill: "red" }
        v4: "V4" { style.fill: "bad value" }
        v5: "V5" { style.fill: "" }
        v6: "V6" { style.fill: "12345" }
        a -> v1
      D2
      out = translate(source)

      expect(out).to include('r("r")', 'c(("c"))', 'd{"d"}', 'y[("y")]')
      expect(out).to include('s(["s"])', 'h{{"h"}}', 'p[/"p"/]', 'q[["q"]]')
      expect(out).to include('u["u"]', "style v1 fill:#abc")
      expect(out).to include("style v3 fill:red")
      expect(out).not_to include("style v4", "style v5", "style v6")
    end

    it "renders sequence layouts with all sequence arrows and accessibility text" do
      source = <<~'D2'
        layout: sequence
        vars: {
          title: "Seq title"
          description: "Seq description"
        }
        s: "S" { shape: sequence }
        sequence: "Container"
        Alice: "Alice\nA"
        Bob: "Bob"
        Alice -> Bob: "Hello\nWorld"
        Alice <- Bob: Reply
        Alice -- Bob
        Alice <-> Bob
        _ -> Alice: from root
      D2
      out = translate(source)

      expect(out).to include("accTitle: Seq title", "accDescr: Seq description")
      expect(out).to include("Alice A", "Alice->>Bob: Hello World")
      expect(out).to include("Alice->>Bob: Reply", "Alice-->>Bob", "Alice<<->>Bob")
      expect(out).not_to include("participant s ")
      expect(out).not_to include("participant sequence ")
    end

    it "covers edge-case tokenizer, property and resolution branches" do
      sources = [
        "direction: right\na->b\n",
        "direction: right\na: \"line1\nline2\"\na -> b\n",
        "direction: right\n*: { a: { b: 1 } }\na -> b\n",
        "direction: right\na foo {",
        "direction: right\na foo { { } }\na -> b\n",
        "direction: right\n.: \"x\"\na -> b\n",
        "direction: right\na:",
        "direction: right\na: \"x\"",
        "direction: right\na: \"x\"; b: \"y\"\na -> b",
        "direction: right\na: {\n  label:\n}\na -> b\n",
        "direction: right\na: { style: { fill: } }\na -> b\n",
        "direction: right\nclasses.foo.label:\na: { class: foo }\na -> b\n",
        "direction: right\nclasses.single: \"Label\"\na -> b\n",
        "direction: right\nvars.x:\na -> b\n",
        "direction: right\nclasses.foo.label",
        "direction: right\na -> .\n",
        "direction: right\na -> b",
        "direction: right\na -> b: { style.fill: red }\n",
        "direction: right\na -> b: { style.fill: }\n",
        "direction: right\nouter: { foo: \"F\"\n _.bar: \"B\"\n foo -> _.bar }\na -> b\n",
        "direction: right\nouter: { inner: \"I\"\n _.x -> inner: x }\n",
        "direction: right\nx: \"X\" { shape: sequence_diagram }\na -> b\n",
        "direction: right\nn: \"N\" { class: missing }\na -> b\n",
        "direction: right\nclasses: { shapeonly: { shape: circle }\n foo: { label: \"Foo\" } }\nn: { class: [shapeonly, foo] }\na -> b\n",
        "direction: right\nt: { shape: text\n style: { fill: red; stroke: blue } }\na -> b\n",
        "direction: right\nusers: { shape: sql_table }\na -> b\n",
        "direction: right\nstyle:",
        "direction: right\nvars:",
        "direction: right\nclasses:",
        "direction: right\nvars.x:",
        "direction: right\nclasses.foo.label:",
        "direction: right\nclasses: { foo: }\na -> b",
        "direction: right\nclasses: { foo: { label: } }\na -> b",
        "direction: right\na: foo",
        "direction: right\na -> b: { style: { fill: } }",
      ]
      sources.each do |source|
        expect { translate(source) }.not_to raise_error
      end
      expect(translate("direction: right\na: \"x\"; b: \"y\"\na -> b"))
        .to include('b["y"]')
    end

    it "detects sequence diagrams declared by shape alone and without accessibility text" do
      source = <<~D2
        shape: sequence
        Alice: "Alice"
        Bob: "Bob"
        Alice -> Bob
      D2
      out = translate(source)

      expect(out).to start_with("sequenceDiagram")
      expect(out).not_to include("accTitle", "accDescr")
      expect(out).to include("Alice->>Bob")
    end
  end
end
# rubocop:enable Layout/LineLength, Metrics, RSpec/ExampleLength, RSpec/MultipleExpectations
