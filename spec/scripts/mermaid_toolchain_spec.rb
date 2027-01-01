# frozen_string_literal: true

require_relative "../../scripts/mermaid_toolchain"

RSpec.describe MermaidToolchain do
  let(:expected) do
    { "node" => "22.23.1", "npm" => "10.9.8",
      "mermaid" => "13.0.0",
      "font" => { "package" => "@fontsource/noto-sans", "version" => "5.3.0",
                  "integrity" => "sha512-font", "family" => "Noto Sans",
                  "files" => { "regular.woff2" => "abc" } } }
  end
  let(:changed) { expected.merge("mermaid" => "13.0.1") }

  before do
    described_class.instance_variable_set(:@checked, nil)
    allow(described_class).to receive(:provenance).and_return(expected)
  end

  it "accepts an exact resolved toolchain" do
    allow(described_class).to receive(:resolved_provenance).and_return(expected)

    expect(described_class.verify_toolchain).to eq(expected)
  end

  it "fails when a resolved dependency drifts" do
    allow(described_class).to receive(:resolved_provenance).and_return(changed)

    expect { described_class.verify_toolchain }
      .to raise_error(described_class::DriftError,
                      /mermaid: expected "13\.0\.0", got "13\.0\.1"/)
  end

  it "uses the DOM-free Mermaid 13 oracle script with pinned configuration" do
    allow(described_class).to receive(:resolved_provenance).and_return(expected)

    expect(described_class.command("-i", "in.mmd", "-o", "out.svg"))
      .to eq(expected_command)
  end

  it "asks the DOM-free script for its version" do
    allow(described_class).to receive(:resolved_provenance).and_return(expected)

    expect(described_class.version_command)
      .to eq(["node", described_class::ORACLE_SCRIPT, "--version"])
  end

  def expected_command
    [
      "node", described_class::ORACLE_SCRIPT,
      "--configFile", described_class::CONFIG_PATH,
      "-i", "in.mmd", "-o", "out.svg"
    ]
  end
end
