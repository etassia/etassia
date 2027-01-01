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
end
# rubocop:enable Layout/LineLength, Metrics, RSpec/ExampleLength, RSpec/MultipleExpectations
