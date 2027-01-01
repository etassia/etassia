# frozen_string_literal: true

require_relative "text_measurement/arial_advances"
require_relative "text_measurement/arial_kerning"
require_relative "text_measurement/dejavu_advances"
require_relative "text_measurement/dejavu_kerning"
require_relative "text_measurement/trebuchet_advances"
require_relative "text_measurement/trebuchet_kerning"
require_relative "text_measurement/times_advances"
require_relative "text_measurement/times_kerning"

module Etassia
  # Measures text dimensions for layout in pure Ruby: no font file is read at
  # runtime. Width is the sum of per-glyph advances plus kerning from the
  # generated tables read out of the pinned fonts through fontisan.
  #
  # BOUNDS (EXACT): every codepoint in the face table (hmtx advances in
  # Liberation Sans for the Arial faces, and in Arial wherever Arial has the
  # glyph; Trebuchet MS, DejaVu Sans and Times New Roman in their Regular,
  # Bold, Italic and Bold Italic faces) and their GPOS/kern pairs. Kerning is
  # applied by default for Arial, Trebuchet and Times; DejaVu kerning is
  # available with kerning: true (PlantUML JAR textLength sums hmtx advances
  # without kerning). CJK and fullwidth are fixed at 1.0 em, the four Arabic
  # ligatures in OUTLIERS and zero-width marks are measured in Chrome.
  # ESTIMATES: emoji, and any pictographic character followed by U+FE0F, at
  # 1.5 em; any other codepoint at 1.0 em. A ZWJ sequence counts each emoji.
  # DOES NOT BOUND: a font the viewer substitutes for a glyph a face lacks,
  # other stacks (Verdana up to 1.19 times wider), shaping beyond OUTLIERS.
  # Callers that need room use Renderer::Base#reserved_text_width.
  #
  # @example Basic usage
  #   TextMeasurement.measure("Hello", font_size: 14)
  #   # => { width: 31.892, height: 14.0 }
  #
  # @example With dimension overrides
  #   TextMeasurement.measure("Text", font_size: 12, width: 100, height: 20)
  #   # => { width: 100, height: 20 }
  class TextMeasurement
    # Text height as ratio of font size
    HEIGHT_RATIO = 1.0

    # Per-mille em for a codepoint no rule below knows.
    DEFAULT_ADVANCE = 1000
    EMOJI_ADVANCE = 1500
    MONOSPACE_ADVANCE = 600
    # DejaVu Sans Mono: 1233 units of 2048 per glyph.
    DEJAVU_MONO_ADVANCE = 1233 * 1000.0 / 2048
    SPACE_ADVANCE = ArialAdvances::TABLE.fetch(0x20)

    # SVG draws one <text> as ONE line: a tab, newline or carriage return is
    # collapsed to a space. A CRLF is counted twice (an over-estimate).
    SVG_WHITESPACE = /[\t\n\r]/
    ASCII_WHITESPACE = [9, 10, 13].freeze

    # Codepoints whose width comes from ligature substitution, so no
    # per-character rule describes them. Chrome measured 1.234, 1.025, 1.221
    # and 6.489 em; these round up.
    OUTLIERS = {
      0xFDFA => 1250, 0xFDFB => 1050, 0xFDFC => 1250, 0xFDFD => 6500
    }.freeze

    # The faces a caller can ask for. A codepoint a face lacks falls back to
    # the default one.
    FACE_TABLES = {
      arial: ArialAdvances::TABLE,
      arial_bold: ArialAdvances::BOLD,
      arial_italic: ArialAdvances::ITALIC,
      arial_bold_italic: ArialAdvances::BOLD_ITALIC,
      trebuchet: TrebuchetAdvances::TABLE,
      trebuchet_bold: TrebuchetAdvances::BOLD,
      trebuchet_italic: TrebuchetAdvances::ITALIC,
      trebuchet_bold_italic: TrebuchetAdvances::BOLD_ITALIC,
      dejavu: DejaVuAdvances::REGULAR,
      dejavu_bold: DejaVuAdvances::BOLD,
      dejavu_italic: DejaVuAdvances::ITALIC,
      dejavu_bold_italic: DejaVuAdvances::BOLD_ITALIC,
      times: TimesAdvances::TABLE,
      times_bold: TimesAdvances::BOLD,
      times_italic: TimesAdvances::ITALIC,
      times_bold_italic: TimesAdvances::BOLD_ITALIC,
    }.freeze

    KERNING_TABLES = {
      arial: ArialKerning::PAIRS,
      arial_bold: ArialKerning::BOLD_PAIRS,
      arial_italic: ArialKerning::ITALIC_PAIRS,
      arial_bold_italic: ArialKerning::BOLD_ITALIC_PAIRS,
      trebuchet: TrebuchetKerning::PAIRS,
      trebuchet_bold: TrebuchetKerning::BOLD_PAIRS,
      trebuchet_italic: TrebuchetKerning::ITALIC_PAIRS,
      trebuchet_bold_italic: TrebuchetKerning::BOLD_ITALIC_PAIRS,
      dejavu: DejaVuKerning::PAIRS,
      dejavu_bold: DejaVuKerning::BOLD_PAIRS,
      dejavu_italic: DejaVuKerning::ITALIC_PAIRS,
      dejavu_bold_italic: DejaVuKerning::BOLD_ITALIC_PAIRS,
      times: TimesKerning::PAIRS,
      times_bold: TimesKerning::BOLD_PAIRS,
      times_italic: TimesKerning::ITALIC_PAIRS,
      times_bold_italic: TimesKerning::BOLD_ITALIC_PAIRS,
    }.freeze

    KERNING_UNITS_PER_EM = 2048.0
    KERNING_BREAK = 0xFFFD
    UNKERNED_FACES = %i[
      dejavu dejavu_bold dejavu_italic dejavu_bold_italic
    ].freeze

    ZERO_WIDTH = /[\p{Mn}\p{Me}\p{Cf}\p{Cc}]/
    EMOJI = /\p{Extended_Pictographic}/
    # Ruby 4 moved to Unicode 17, where U+266D no longer matches
    # Extended_Pictographic. Keep the measured width independent of the
    # Unicode tables bundled with the running Ruby.
    PINNED_PICTOGRAPHS = [0x266D].freeze

    # A pictographic character plus U+FE0F asks for the emoji glyph, even for
    # one the table has as text (U+00A9 is 0.737 em as text, 1.0 em as emoji
    # in Chrome). Any other character is a cluster of its own.
    CLUSTER = /#{EMOJI}\uFE0F|./m

    # Measures the approximate dimensions of text.
    #
    # @param text [String] the text to measure, as one line: a caller that
    #   draws several lines measures each line on its own
    # @param font_size [Numeric] the font size in points
    # @param width [Numeric, nil] optional width override
    # @param height [Numeric, nil] optional height override
    # @param monospace [Boolean] measure for a monospace font-family
    # @return [Hash] hash with :width and :height keys
    def self.measure(text, font_size:, width: nil, height: nil,
                     monospace: false)
      {
        width: width || calculate_width(text, font_size, monospace, :arial),
        height: height || calculate_height(font_size),
      }
    end

    # Measures text in a face other than the default, with the default
    # standing in for a codepoint the face lacks.
    #
    # @param text [String] the text to measure, as one line
    # @param font_size [Numeric] the font size in points
    # @param face [Symbol] a face in FACE_TABLES (regular, bold, italic and
    #   bold italic for Arial, Trebuchet, DejaVu and Times)
    # @param kerning [Boolean, nil] override the face's kerning default
    # @return [Hash] hash with :width and :height keys
    def self.measure_in(face, text, font_size:, kerning: nil)
      {
        width: calculate_width(text, font_size, false, face,
                               kerning: kerning),
        height: calculate_height(font_size),
      }
    end

    # Kerning adjustment of text in a face, in pixels at font_size.
    # @param face [Symbol] a face in KERNING_TABLES
    # @return [Float] signed adjustment
    def self.kerning_adjustment(text, face:, font_size: 1000.0)
      units = kerning_units(text, face)
      units * font_size / KERNING_UNITS_PER_EM
    end

    # Measures text in the `monospace` family PlantUML's JAR resolves to,
    # DejaVu Sans Mono: every glyph advances 1233/2048 em (a combining mark
    # or control character advances nothing).
    #
    # @param text [String] the text to measure, as one line
    # @param font_size [Numeric] the font size in points
    # @return [Hash] hash with :width and :height keys
    def self.measure_mono(text, font_size:)
      cells = normalize(text).scan(CLUSTER).count do |cluster|
        !cluster.match?(ZERO_WIDTH)
      end
      { width: cells * DEJAVU_MONO_ADVANCE * font_size / 1000.0,
        height: calculate_height(font_size) }
    end

    # @return [Float] the width of the text drawn as one line
    def self.calculate_width(text, font_size, monospace, face, kerning: nil)
      normalized = normalize(text)
      width = base_width(normalized, font_size, monospace, face)
      return width unless kerning_enabled?(face, monospace, kerning)

      apply_kerning(width, normalized, font_size, face)
    end

    def self.base_width(normalized, font_size, monospace, face)
      total = if normalized.ascii_only?
                ascii_width(normalized, monospace, face)
              else
                normalized.scan(CLUSTER).sum do |cluster|
                  width_for_cluster(cluster, monospace, face)
                end
              end
      total * font_size / 1000.0
    end

    def self.width_for_cluster(cluster, monospace, face)
      return EMOJI_ADVANCE if cluster.length == 2

      advance(cluster, monospace, face)
    end

    def self.apply_kerning(width, normalized, font_size, face)
      units = kerning_units_normalized(normalized, face)
      return width if units.zero?

      width + (units * font_size / KERNING_UNITS_PER_EM)
    end

    def self.kerning_enabled?(face, monospace, override)
      return false if monospace
      return override unless override.nil?

      !UNKERNED_FACES.include?(face)
    end

    # Signed kerning adjustment units for text in a face.
    # @param text [String] one line of text
    # @param face [Symbol] a face in KERNING_TABLES
    # @return [Integer] design units
    def self.kerning_units(text, face)
      kerning_units_normalized(normalize(text), face)
    end

    def self.kerning_units_normalized(normalized, face)
      table = KERNING_TABLES[face]
      return 0 unless table

      kerning_codes(normalized).each_cons(2).sum do |left, right|
        table.fetch(left.chr(Encoding::UTF_8) + right.chr(Encoding::UTF_8), 0)
      end
    end

    def self.kerning_codes(normalized)
      chars = normalized.chars
      codes = []
      index = 0
      while index < chars.length
        index, code = kerning_step(chars, index)
        codes << code if code
      end
      codes
    end

    def self.kerning_step(chars, index)
      if chars[index].match?(EMOJI) && chars[index + 1] == "\uFE0F"
        return [index + 2, KERNING_BREAK]
      end

      [index + 1, kerning_code(chars[index])]
    end

    def self.kerning_code(char)
      return 0x20 if ASCII_WHITESPACE.include?(char.ord)
      return nil if char.match?(ZERO_WIDTH)

      char.ord
    end

    def self.ascii_width(text, monospace, face)
      text.each_byte.sum { |code| ascii_advance(code, monospace, face) }
    end

    def self.ascii_advance(code, monospace, face)
      return whitespace_advance(monospace) if ASCII_WHITESPACE.include?(code)
      return 0 if code < 32 || code == 127

      table = FACE_TABLES.fetch(face)[code] || ArialAdvances::TABLE[code]
      table_advance(table, monospace)
    end

    # @return [Integer] the advance of one character in per-mille em
    def self.advance(char, monospace, face)
      return whitespace_advance(monospace) if char.match?(SVG_WHITESPACE)
      return 0 if char.match?(ZERO_WIDTH)

      code = char.ord
      table = FACE_TABLES.fetch(face)[code] || ArialAdvances::TABLE[code]
      return table_advance(table, monospace) if table

      OUTLIERS.fetch(code) { fallback_advance(char, monospace) }
    end

    # Monospace keeps a zero advance (combining marks) at zero.
    def self.table_advance(table, monospace)
      monospace && table.positive? ? MONOSPACE_ADVANCE : table
    end

    def self.whitespace_advance(monospace)
      monospace ? MONOSPACE_ADVANCE : SPACE_ADVANCE
    end

    def self.fallback_advance(char, monospace)
      return EMOJI_ADVANCE if PINNED_PICTOGRAPHS.include?(char.ord) ||
        char.match?(EMOJI)

      monospace ? MONOSPACE_ADVANCE : DEFAULT_ADVANCE
    end

    # Never raises on an undecodable string: a layout must not fail on bytes.
    # The final re-tag is needed for UTF-8 too: a string can carry a byte no
    # reader accepts while valid_encoding? still says yes, and only a re-scan
    # of the bytes sees it. Ruby 3.3 to 4.0 transcode from CESU-8 and the
    # UTF8-DoCoMo/KDDI/SoftBank family into exactly that; 4.1 replaces the
    # malformed sequence with valid UTF-8 instead.
    def self.normalize(text)
      string = text.to_s
      unless string.encoding == Encoding::UTF_8
        string = string.encode(Encoding::UTF_8, invalid: :replace,
                                                undef: :replace)
      end
      string.b.force_encoding(Encoding::UTF_8).scrub
    rescue EncodingError
      string.b.encode(Encoding::UTF_8, invalid: :replace, undef: :replace)
    end

    # @return [Float] the calculated height
    def self.calculate_height(font_size)
      font_size * HEIGHT_RATIO
    end

    private_class_method :calculate_width, :calculate_height, :advance,
                         :fallback_advance, :table_advance, :whitespace_advance,
                         :normalize, :ascii_width, :ascii_advance,
                         :base_width, :width_for_cluster, :apply_kerning,
                         :kerning_enabled?, :kerning_units_normalized,
                         :kerning_codes, :kerning_step, :kerning_code
  end
end
