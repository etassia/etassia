# frozen_string_literal: true

# rubocop:disable Layout/LineLength, Metrics, RSpec/ExampleLength, RSpec/MultipleExpectations

require "spec_helper"
require "json"
require "open3"
require "etassia/notation/plantuml"

RSpec.describe Etassia::DimExport do
  include_context "with an isolated notation registry"

  before do
    next if Etassia::Notation.ids.include?(:plantuml)

    Etassia::Notation.register(Etassia::Notation::PlantUML)
  end

  it "exports a Mermaid flowchart as DIM JSON" do
    source = "flowchart TD\n  A[Start] -->|go| B[End]\n"
    doc = JSON.parse(described_class.from_source(source))

    expect(doc["dim"]).to eq("0.1")
    expect(doc["notation"]).to eq("mermaid-flowchart")
    expect(doc["graph"]["children"].map { |n| n["id"] }).to eq(%w[A B])
    expect(doc["graph"]["children"].first["content"].first["text"]).to eq("Start")
    expect(doc["graph"]["edges"].first["label"]["text"]).to eq("go")
  end

  it "exports DOT translated to a flowchart as DIM JSON" do
    source = "digraph G { A -> B; }"
    doc = JSON.parse(described_class.from_source(source))

    expect(doc["notation"]).to eq("mermaid-flowchart")
    expect(doc["graph"]["children"].map { |n| n["id"] }).to eq(%w[A B])
    expect(doc["graph"]["edges"].length).to eq(1)
  end

  it "exports a PlantUML class diagram IR graph as DIM JSON" do
    source = "@startuml\nclass Shape\nShape --> Point\n@enduml\n"
    doc = JSON.parse(described_class.from_source(source, notation: :plantuml))

    expect(doc["notation"]).to eq("plantuml-class-diagram")
    labels = doc["graph"]["children"].map { |n| n["content"].first["text"] }
    expect(labels).to include("Shape", "Point")
  end

  it "refuses diagram types without a DIM mapping" do
    expect { described_class.from_source("pie\n  \"a\": 1\n") }
      .to raise_error(Etassia::Engine::PipelineError, /DIM export/)
  end

  it "is available through etassia render --dump-dim" do
    out, _err, status = Open3.capture3("bundle", "exec", "etassia",
                                       "render", "--dump-dim", stdin_data: "flowchart TD\n A-->B\n")
    expect(status.exitstatus).to eq(0)
    expect(JSON.parse(out)["dim"]).to eq("0.1")
  end
end
# rubocop:enable Layout/LineLength, Metrics, RSpec/ExampleLength, RSpec/MultipleExpectations
