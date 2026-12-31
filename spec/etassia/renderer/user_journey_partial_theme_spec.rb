# frozen_string_literal: true

require "spec_helper"
require "digest"
require "rexml/document"
require "rexml/xpath"

RSpec.describe Etassia::Renderer::UserJourney do
  let(:source) do
    <<~MERMAID
      journey
        title My Journey
        section Shopping
          Browse products: 5: Customer
    MERMAID
  end
  let(:partial_theme) do
    Etassia::Theme.new(
      name: "partial", colors: Etassia::Theme::ColorPalette.new,
    )
  end
  let(:partial_document) do
    diagram = Etassia::Parser::UserJourney.new.parse(source)
    scene = Etassia::Layout::UserJourney.new.call(diagram, theme: partial_theme)
    xml = described_class.new(theme: partial_theme).render(scene).to_xml
    REXML::Document.new(xml)
  end

  it "preserves the exact default render" do
    expect(Digest::SHA256.hexdigest(Etassia.render(source)))
      .to eq("4641a6e1d3e819718a6b2b676446d1e0994a12cf7d652d90867cde3ec95c442d")
  end

  it "does not inject neutral paint into a scalar-empty partial theme" do
    expect(neutral_paints(partial_document).compact).to be_empty
  end

  it "fills absent categorical palettes from the default theme" do
    colors = Etassia::Theme::Registry.get(:default).colors
    section = colors.user_journey_section_palette.first
    actor = colors.user_journey_actor_palette.first

    expect(categorical_fills(partial_document))
      .to eq([section, section, "#fff", "#fff", "#FFF8DC", actor, actor])
  end

  def neutral_paints(document)
    selected_paints(document) + facial_paints(document)
  end

  def selected_paints(document)
    neutral_selectors.flat_map do |expression, attribute|
      xpath(document, expression).map do |element|
        element.attributes[attribute]
      end
    end
  end

  def neutral_selectors
    [
      ["//circle[starts-with(@class,'actor-')]", "stroke"],
      ["//rect[contains(@class,'section') or contains(@class,'task')]",
       "stroke"],
      ["//*[@class='task-line']", "stroke"],
      ["//circle[@class='face']", "stroke"],
      ["//line[not(@class)]", "stroke"],
      ["//path[not(@class)]", "fill"],
    ]
  end

  def facial_paints(document)
    facial = xpath(document, "//circle[not(@class)]") +
      xpath(document, "//*[@class='mouth']")
    attributes = %w[fill stroke]
    facial.flat_map do |element|
      attributes.map { |attribute| element.attributes[attribute] }
    end
  end

  def categorical_fills(document)
    elements = xpath(document, "//rect[contains(@class,'section') or " \
                               "contains(@class,'task')]")
    elements += xpath(document, "//text[contains(@class,'section') or " \
                                "@class='task']")
    elements += xpath(document, "//circle[@class='face']")
    elements += xpath(document, "//circle[starts-with(@class,'actor-')]")
    elements.map { |element| element.attributes["fill"] }
  end

  def xpath(document, expression)
    REXML::XPath.match(document, expression)
  end
end
