# frozen_string_literal: true

# rubocop:disable Layout/LineLength, RSpec/ExampleLength, RSpec/MultipleExpectations

require "spec_helper"
require "digest"
require "rexml/document"
require "open3"

RSpec.describe Etassia::Metadata do
  let(:source) { "flowchart TD\n  A --> B\n" }

  it "leaves default output byte-identical without attributes" do
    expect(Etassia.render(source)).not_to include("data-etassia-")
  end

  it "embeds the SVG hash and version triple when enabled" do
    plain = Etassia.render(source)
    root = REXML::Document.new(Etassia.render(source, metadata: true)).root
    triple = JSON.parse(root.attributes["data-etassia-version-triple"])

    expect(root.attributes["data-etassia-svg-sha256"])
      .to eq(Digest::SHA256.hexdigest(plain))
    expect(triple["document"]).to eq("0.2")
    expect(triple["layout_engine"]).to eq("elkr")
  end

  it "returns an SVG without a root tag unchanged" do
    expect(described_class.inject("not-svg")).to eq("not-svg")
  end

  it "injects metadata through Engine#render" do
    svg = Etassia::Engine.new.render(source, metadata: true)
    expect(svg).to include("data-etassia-svg-sha256")
  end

  it "injects metadata through the CLI --metadata flag" do
    out, _err, status = Open3.capture3(
      "bundle", "exec", "etassia", "render", "--metadata", "-",
      stdin_data: source
    )
    expect(status.exitstatus).to eq(0)
    expect(out).to include("data-etassia-svg-sha256=")
  end
end
# rubocop:enable Layout/LineLength, RSpec/ExampleLength, RSpec/MultipleExpectations
