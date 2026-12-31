# frozen_string_literal: true

require "digest"
require "rexml/document"
require "rexml/xpath"
require "spec_helper"
require "etassia/notation/plantuml"

RSpec.describe Etassia::Notation::PlantUML::Sequence::Renderer do
  include_context "with an isolated notation registry"

  before do
    Etassia::Notation.send(:entries).delete(:plantuml)
    Etassia::Notation.register(Etassia::Notation::PlantUML)
  end

  let(:source) do
    <<~PLANTUML
      @startuml
      A -> B : hi
      note right : a note
      @enduml
    PLANTUML
  end
  let(:paint_attributes) do
    {
      note_fill: ["//*[starts-with(@id, 'note-')]/path", "fill"],
      node_fill: ["//*[@id='participant-A-20.0']/rect", "fill"],
      node_stroke: ["//*[@id='participant-A-20.0']/rect", "stroke"],
      edge_stroke: ["//*[@id='message-1']/path", "stroke"],
      label_text: ["//*[@id='message-1']/text", "fill"],
    }
  end

  def paint_roles(theme)
    svg = Etassia.render(source, notation: :plantuml, theme: theme)
    document = REXML::Document.new(svg)

    paint_attributes.to_h do |role, (xpath, attribute)|
      element = REXML::XPath.first(document, xpath)
      [role, element.attributes[attribute]]
    end
  end

  def expected_paint_roles(theme)
    paint_attributes.keys.to_h do |role|
      [role, theme.colors.public_send(role)]
    end
  end

  it "preserves the default SVG bytes" do
    svg = Etassia.render(source, notation: :plantuml)

    expect(Digest::SHA256.hexdigest(svg))
      .to eq("3e98570105da5a5336b79865f4cfef97a9671568274b1dd56bc146c921db2f6a")
  end

  it "uses every built-in theme's sequence paint roles" do
    %i[light dark high_contrast].each do |name|
      theme = Etassia::Theme::Registry.get(name)

      expect(paint_roles(theme)).to eq(expected_paint_roles(theme))
    end
  end

  it "paints the default theme with the PlantUML skin" do
    expect(paint_roles(Etassia::Theme::Registry.get(:default)))
      .to eq(note_fill: "#FEFFDD", node_fill: "#E2E2F0",
             node_stroke: "#181818", edge_stroke: "#181818",
             label_text: "#000000")
  end

  it "leaves omitted scalar paint roles unpainted" do
    theme = Etassia::Theme::Registry.get(:light).dup
    theme.colors = Etassia::Theme::ColorPalette.new

    expect(paint_roles(theme).values).to eq([nil, nil, nil, nil, nil])
  end
end
