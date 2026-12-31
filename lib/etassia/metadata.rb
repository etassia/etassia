# frozen_string_literal: true

require "digest"
require_relative "version_triple"

module Etassia
  # Opt-in SVG metadata: embeds the version triple and the SHA-256 of the
  # SVG bytes before injection into the root <svg> element as data attributes.
  # Off by default so default rendering bytes stay unchanged.
  module Metadata
    module_function

    def inject(svg, runtime: "ruby", renderer_version: Etassia::VERSION)
      hash = Digest::SHA256.hexdigest(svg)
      triple = escape_attr(
        VersionTriple.json(runtime: runtime,
                           renderer_version: renderer_version),
      )
      attrs = %( data-etassia-svg-sha256="#{hash}" ) +
        %(data-etassia-version-triple="#{triple}")
      pos = svg.index(">")
      return svg unless pos

      "#{svg[0...pos]}#{attrs}#{svg[pos..]}"
    end

    def escape_attr(text)
      text.to_s.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;")
        .gsub('"', "&quot;")
    end
  end
end
