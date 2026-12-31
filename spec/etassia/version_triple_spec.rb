# frozen_string_literal: true

require "json"
require "spec_helper"

RSpec.describe Etassia::VersionTriple do
  let(:info) { described_class.to_h }
  let(:flat) do
    {
      "document" => "0.1", "layout_engine" => "elkr",
      "layout_engine_version" => "0.2.0", "algorithm" => "layered",
      "renderer" => "etassia", "renderer_version" => Etassia::VERSION,
      "runtime" => "ruby"
    }
  end
  let(:nested) do
    {
      "document" => "0.1",
      "layout_engine" => { "name" => "elkr", "version" => "0.2.0",
                           "algorithm" => "layered" },
      "renderer" => { "name" => "etassia", "version" => Etassia::VERSION,
                      "runtime" => "ruby" },
    }
  end

  describe ".to_h" do
    it "reports the document, layout engine and renderer members" do
      expect(info).to include(flat)
    end

    it "nests the structured triple" do
      expect(info["triple"]).to eq(nested)
    end
  end

  describe ".json" do
    it "serializes the triple as JSON" do
      parsed = JSON.parse(described_class.json)

      expect([parsed["document"],
              parsed.dig("triple", "layout_engine", "algorithm")])
        .to eq(["0.1", "layered"])
    end
  end
end
