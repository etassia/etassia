# frozen_string_literal: true

require "digest"
require "spec_helper"
require "etassia/renderer/info"

RSpec.describe Etassia::Renderer::Info do
  subject(:svg) do
    scene = Etassia::Layout::Info.from_graph({ show_info: false }, theme: theme)
    described_class.new(theme: theme).render(scene)
  end

  let(:theme) { Etassia::Theme::Registry.get(:default) }

  %i[default light dark high_contrast].each do |theme_name|
    context "with the #{theme_name} theme" do
      let(:theme) { Etassia::Theme::Registry.get(theme_name) }

      it "uses the label text role" do
        expect(label.fill).to eq(theme.colors.label_text)
      end
    end
  end

  it "preserves the default SVG bytes" do
    expect(Digest::SHA256.hexdigest(svg.to_xml))
      .to eq("431ace3fc418473946fe5609c6aeda020b6175c70e9b689ca59029bece0f4427")
  end

  context "with a scalar-empty partial theme" do
    let(:theme) do
      Etassia::Theme.new(
        colors: Etassia::Theme::ColorPalette.new,
        typography: Etassia::Theme::Typography.new,
      )
    end

    it "leaves the fill unset and retains the typography fallback" do
      expect([label.fill, label.font_family]).to eq([nil, "Arial, sans-serif"])
    end
  end

  def label
    svg.children.grep(Etassia::Svg::Text).first
  end
end
