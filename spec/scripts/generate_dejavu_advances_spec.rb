# frozen_string_literal: true

require "spec_helper"

RSpec.describe "scripts/generate_font_metrics.rb", :aggregate_failures,
               type: :task do
  let(:tool) do
    script = File.expand_path("../../scripts/generate_font_metrics.rb",
                              __dir__)
    mod = Module.new
    mod.module_eval(File.read(script), script)
    mod::GenerateFontMetrics
  end

  it "joins consecutive codepoints into one run" do
    expect(tool.consecutive_runs({ 0x41 => 1, 0x42 => 2, 0x44 => 4 }))
      .to eq([[0x41, [1, 2]], [0x44, [4]]])
  end

  it "writes runs with codepoint markers every sixteen values" do
    table = (0x41..0x52).to_h { |cp| [cp, cp] }
    lines = tool.data_lines(table).lines

    expect(lines.length).to eq(2)
    expect(lines.first).to start_with("        U+0041: 65 66")
    expect(lines.last).to eq("        81 82\n")
  end

  it "names multi-word face constants in upper snake case" do
    expect(tool.const_name("BoldItalic")).to eq("BOLD_ITALIC")
  end

  it "renders a family with its named face tables" do
    source = tool.advances_source("arial", { "Regular" => { 0x41 => 10 } })

    expect(source).to include("module ArialAdvances", "DATA = <<~RUNS")
  end

  it "renders kerning pairs as heredoc runs" do
    pairs = { (0x41 << 16) | 0x56 => -152, (0x20 << 16) | 0x41 => -113 }
    source = tool.kerning_source("arial", { "Regular" => pairs })

    expect(source).to include("U+0041: 0056 -152", "U+0020: 0041 -113")
  end
end
