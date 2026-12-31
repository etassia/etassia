# frozen_string_literal: true

# rubocop:disable Layout/LineLength, RSpec/ExampleLength, RSpec/MultipleExpectations

require "tmpdir"
require "spec_helper"
require_relative "../../scripts/github_action_render"

RSpec.describe GithubActionRender do
  around do |example|
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) { example.run }
    end
  end

  it "renders a diagram and writes a deterministic manifest" do
    File.write("sample.mmd", "flowchart TD\n  A --> B\n")
    manifest = "etassia-manifest.json"

    expect(described_class.run(patterns: "*.mmd", check: false, manifest_path: manifest))
      .to be(true)
    expect(File.read("sample.svg")).to include("<svg")
    data = JSON.parse(File.read(manifest))
    expect(data["files"].first["source"]).to eq("sample.mmd")
    expect(data["version_triple"]).to be_a(Hash)
  end

  it "fails check mode when the committed SVG differs" do
    File.write("sample.mmd", "flowchart TD\n  A --> B\n")
    described_class.run(patterns: "*.mmd", check: false, manifest_path: "m.json")
    File.write("sample.svg", "stale")

    expect(described_class.run(patterns: "*.mmd", check: true, manifest_path: "m.json"))
      .to be(false)
  end
end
# rubocop:enable Layout/LineLength, RSpec/ExampleLength, RSpec/MultipleExpectations
