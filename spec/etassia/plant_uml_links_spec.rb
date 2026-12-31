# frozen_string_literal: true

require "spec_helper"

RSpec.describe Etassia::PlantUmlLinks do
  let(:svg) do
    '<svg><text fill="#000">[[https://example.com]]</text>' \
      "<text>[[[https://www.plantuml.com]]]</text></svg>"
  end
  let(:source) { "@startuml\nnote: [[https://example.com]]\n@enduml" }

  it "wraps PlantUML link text elements in anchors" do
    out = described_class.rewrite(svg, source)

    expect(out).to include(
      '<a href="https://example.com"><text fill="#000">https://example.com</text></a>',
      '<a href="https://www.plantuml.com"><text>https://www.plantuml.com</text></a>',
    )
  end

  it "leaves non-PlantUML sources untouched" do
    expect(described_class.rewrite(svg, "flowchart TD\nA")).to eq(svg)
  end

  it "leaves link-free sources untouched" do
    expect(described_class.rewrite("<svg><text>plain</text></svg>", source))
      .to eq("<svg><text>plain</text></svg>")
  end
end
