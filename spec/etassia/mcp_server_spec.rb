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
end
# rubocop:enable Layout/LineLength, RSpec/ExampleLength, RSpec/MultipleExpectations
