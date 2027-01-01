#!/usr/bin/env ruby
# frozen_string_literal: true

# Regenerates the Trebuchet advance and kerning tables from the pinned fonts
# through fontisan; kept as a single-family entry point for existing scripts.
# The unified generator writes every family and checks pinned font digests.
require_relative "generate_font_metrics"

if __FILE__ == $PROGRAM_NAME
  GenerateFontMetrics.run(File.expand_path("..", __dir__))
end
