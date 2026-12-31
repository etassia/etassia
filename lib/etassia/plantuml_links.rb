# frozen_string_literal: true

module Etassia
  # Rewrites PlantUML [[url]] text elements into SVG anchors without changing
  # the layout positions the renderer produced.
  module PlantUmlLinks
    TEXT = /<text([^>]*)>([^<]*)<\/text>/
    LINK = /\A\[\[\[?([^\s\[\]]+)(?:\s+([^\[\]]+?))?\]?\]\]\z/

    module_function

    def rewrite(svg, source)
      return svg unless source.include?("@start") && source.include?("[[")

      svg.gsub(TEXT) { |whole| rewrite_text(whole) }
    end

    def rewrite_text(whole)
      text = TEXT.match(whole)
      return whole unless text

      match = LINK.match(text[2])
      match ? anchor(match, text[1]) : whole
    end

    def anchor(match, attrs)
      url = escape(match[1])
      label = match[2].to_s.strip
      label = match[1] if label.empty?
      %(<a href="#{url}"><text#{attrs}>#{escape(label)}</text></a>)
    end

    def escape(text)
      text.to_s.gsub("&", "&amp;").gsub('"', "&quot;")
        .gsub("<", "&lt;").gsub(">", "&gt;")
    end
  end
end
