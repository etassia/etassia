# frozen_string_literal: true

# rubocop:disable Layout/LineLength, RSpec/ExampleLength, RSpec/MultipleExpectations
require "spec_helper"

RSpec.describe Etassia::LinkAnchors do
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

  it "returns the input when the text element cannot be matched" do
    expect(described_class.rewrite_text("plain")).to eq("plain")
  end

  it "rewrites links with labels and escaped characters" do
    whole = "<text>[[https://x.test/?a=1&b=2 Label]]</text>"
    expect(described_class.rewrite_text(whole))
      .to eq('<a href="https://x.test/?a=1&amp;b=2"><text>Label</text></a>')
  end

  it "escapes quotes and angle brackets in labels" do
    whole = '<text>[[https://x.test "a &amp; &lt;b&quot;"]]</text>'
    expect(described_class.rewrite_text(whole)).to include("a &amp;amp; &amp;lt;b&amp;quot;")
  end

  it "leaves svg untouched when @start is absent" do
    expect(described_class.rewrite(svg, "note: [[https://x]]")).to eq(svg)
  end
end
# rubocop:enable Layout/LineLength, RSpec/ExampleLength, RSpec/MultipleExpectations
