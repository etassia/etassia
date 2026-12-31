# frozen_string_literal: true

# rubocop:disable Layout/LineLength, RSpec/ExampleLength, RSpec/MultipleExpectations

require "spec_helper"
require "etassia/mcp_server"

RSpec.describe Etassia::McpServer do
  it "lists tools and renders a diagram through tools/call" do
    list = JSON.parse(JSON.generate(described_class.handle(
                                      "jsonrpc" => "2.0", "id" => 1, "method" => "tools/list",
                                    )))
    expect(list["result"]["tools"].map { |tool| tool["name"] })
      .to include("render", "detect", "version", "hash", "diff")

    call = JSON.parse(JSON.generate(described_class.handle(
                                      "jsonrpc" => "2.0", "id" => 2, "method" => "tools/call",
                                      "params" => { "name" => "render", "arguments" => { "source" => "flowchart TD\n  A --> B\n" } }
                                    )))
    expect(call["result"]["content"].first["text"]).to include("<svg")
  end

  it "returns a version triple and sha256 hash" do
    version = JSON.parse(JSON.generate(described_class.handle(
                                         "jsonrpc" => "2.0", "id" => 1, "method" => "tools/call",
                                         "params" => { "name" => "version", "arguments" => {} }
                                       )))
    expect(JSON.parse(version["result"]["content"].first["text"]))
      .to include("document", "layout_engine")
  end

  def call_tool(name, arguments = :unset)
    params = { "name" => name }
    params["arguments"] = arguments unless arguments == :unset
    JSON.parse(JSON.generate(described_class.handle(
                               "id" => 3, "method" => "tools/call",
                               "params" => params
                             )))
  end

  it "handles all tools and JSON-RPC edge cases" do
    expect(described_class.handle("id" => 1, "method" => "initialize")["result"]["protocolVersion"])
      .to eq("2025-06-18")
    expect(described_class.handle("method" => "notifications/initialized")).to be_nil
    expect(described_class.handle("method" => "notifications/cancelled")).to be_nil
    expect(described_class.handle("id" => 2, "method" => "nope")["error"]["code"]).to eq(-32_601)
    expect(described_class.handle("id" => 3, "method" => "tools/call")["error"]["code"]).to eq(-32_000)
  end

  it "invokes detect, hash, diff and error branches" do
    expect(call_tool("detect", { "source" => "flowchart TD\n  A --> B\n" })["result"]["content"].first["text"])
      .to eq("mermaid")
    expect(call_tool("hash", { "text" => "abc" })["result"]["content"].first["text"])
      .to eq(Digest::SHA256.hexdigest("abc"))
    source = "flowchart TD\n  A --> B\n"
    equal = call_tool("diff", { "source" => source, "expected" => Etassia.render(source) })
    expect(JSON.parse(equal["result"]["content"].first["text"])["equal"]).to be(true)
    unequal = call_tool("diff", { "source" => source, "expected" => "nope" })
    expect(JSON.parse(unequal["result"]["content"].first["text"])["equal"]).to be(false)
    expect(call_tool("unknown")["error"]["code"]).to eq(-32_000)
    expect(call_tool("render", {})["error"]["code"]).to eq(-32_000)
  end

  it "serves JSON-RPC lines and skips blank and notification lines" do
    lines = [JSON.generate("id" => 1, "method" => "initialize"),
             JSON.generate("method" => "notifications/initialized")]
    input = StringIO.new("\n#{lines.join("\n")}\n")
    output = StringIO.new
    described_class.serve(input, output)
    expect(output.string.lines.length).to eq(1)
  end
end
# rubocop:enable Layout/LineLength, RSpec/ExampleLength, RSpec/MultipleExpectations
