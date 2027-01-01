#!/usr/bin/env ruby
# frozen_string_literal: true

# Regenerates the TextMeasurement advance and kerning tables from pinned font
# files through fontisan (hmtx, cmap, GPOS/kern). Development-only:
#
#   gem install fontisan
#   ruby scripts/generate_font_metrics.rb
#
# Fontist resolves the installed fonts when available; otherwise the pinned
# font files under FONTIST_PATH (~/.fontist) are used and their SHA-256
# digests checked against FONT_DIGESTS below. No font file is read at runtime.
require "digest"

module GenerateFontMetrics
  RANGES = [
    0x20..0x7E, 0xA0..0x24F, 0x370..0x3FF, 0x400..0x4FF,
    0x2000..0x200A, 0x2010..0x2027, 0x202F..0x205F,
    0x20A0..0x20BF, 0x2100..0x214F, 0x2190..0x21FF
  ].freeze
  LATIN_RANGES = [0x20..0x7E, 0xA0..0x24F].freeze
  TIMES_RANGES = [*LATIN_RANGES, 0xFB02..0xFB02].freeze
  TOLERANCE = 1

  FONT_DIGESTS = {
    "liberation/LiberationSans-Regular.ttf" =>
      "76d04c18ea243f426b7de1f3ad208e927008f961dc5945e5aad352d0dfde8ee8",
    "liberation/LiberationSans-Bold.ttf" =>
      "788abee4c806d660e8aee46689dd8540cd4bb98da03dcc9d171ce3efd99a9173",
    "liberation/LiberationSans-Italic.ttf" =>
      "e5bae5c4cde31f22142753855f4f8fb86da6ff39955ed3c0a11248b0d16948b0",
    "liberation/LiberationSans-BoldItalic.ttf" =>
      "698da70fc191cc5f33ad4d6d3fe830fe4624b898ea2e3169955928b7c491f1ee",
    "trebuc.ttf" =>
      "ec3ffb302488251e1b67fb09dd578b364c5339e27c1cfb26eb627666236453d0",
    "trebucbd.ttf" =>
      "73150ef5306b3651eac743ad570bc956c2ca41f5564e8700c8ae83928827441e",
    "trebucit.ttf" =>
      "db56fdac7d3ba20b7aededcb6ee86c46687489d17b759e1708ea4e2d21e38410",
    "trebucbi.ttf" =>
      "c0a6bdf31f9f2953b2f08a0c1734c892bc825f0fb17c604d420f7acf203a213b",
    "dejavu/DejaVuSans.ttf" =>
      "7da195a74c55bef988d0d48f9508bd5d849425c1770dba5d7bfc6ce9ed848954",
    "dejavu/DejaVuSans-Bold.ttf" =>
      "e6476c1b80502924294eed40894c5b18e06c181444ca953e5334262df9c27724",
    "dejavu/DejaVuSans-Oblique.ttf" =>
      "4af75fa16ee6d3ad43e1ecec41862c24954af26a55c6bb1ebb27bd486a50f5f4",
    "dejavu/DejaVuSans-BoldOblique.ttf" =>
      "eb436dca0c2594b73d8b603b892e374fdfd8d885d25ffb4f18df4c4c0b49e50f",
    "Times.ttf" =>
      "3bbe9306646e401914bd337d380ad0e808aa1d0ecde869e3a8097aac48a56a7f",
    "TimesBd.ttf" =>
      "55b95fc06b6e32ea757fa420163077d8374b8fd8f3be586904203feaa4a19f98",
    "TimesI.ttf" =>
      "fb28b821d4f2ea8f8c9441210b1c8b4a26f799288f9ee276ed8efbac529219ca",
    "TimesBI.ttf" =>
      "0ecfc6ee791cdd71f429ec1afb57486a4a32f8c4796567d384357287c92485f2",
    "Arial.ttf" =>
      "1906a771ed879a5de75a3ff552fbad533827fe7b39e18319ce9d9ae134c346c7",
    "ArialBd.ttf" =>
      "be221654612db226df09f0246de80d4e1aaf07d4484a7117ee34c303358fa44f",
    "ArialI.ttf" =>
      "c8dec6540df60f41c5d571b66146d331b2583c952a89a0f224c396f0aeabb117",
    "ArialBI.ttf" =>
      "722c61a99c1af1413d762d0a3b185dd497fe55b873c8672a0c3c4bfe05d29d92",
  }.freeze

  FAMILIES = {
    "arial" => ["arial_advances.rb", "arial_kerning.rb", {
      "Regular" => "liberation/LiberationSans-Regular.ttf",
      "Bold" => "liberation/LiberationSans-Bold.ttf",
      "Italic" => "liberation/LiberationSans-Italic.ttf",
      "BoldItalic" => "liberation/LiberationSans-BoldItalic.ttf",
    }],
    "trebuchet" => ["trebuchet_advances.rb", "trebuchet_kerning.rb", {
      "Regular" => "trebuc.ttf",
      "Bold" => "trebucbd.ttf",
      "Italic" => "trebucit.ttf",
      "BoldItalic" => "trebucbi.ttf",
    }],
    "dejavu" => ["dejavu_advances.rb", "dejavu_kerning.rb", {
      "Regular" => "dejavu/DejaVuSans.ttf",
      "Bold" => "dejavu/DejaVuSans-Bold.ttf",
      "Italic" => "dejavu/DejaVuSans-Oblique.ttf",
      "BoldItalic" => "dejavu/DejaVuSans-BoldOblique.ttf",
    }],
    "times" => ["times_advances.rb", "times_kerning.rb", {
      "Regular" => "Times.ttf",
      "Bold" => "TimesBd.ttf",
      "Italic" => "TimesI.ttf",
      "BoldItalic" => "TimesBI.ttf",
    }],
  }.freeze

  ARIAL_REFERENCE = {
    "Regular" => "Arial.ttf", "Bold" => "ArialBd.ttf",
    "Italic" => "ArialI.ttf", "BoldItalic" => "ArialBI.ttf"
  }.freeze

  HEADERS = {
    "arial" => ["Liberation Sans (metric-compatible with Arial), Regular,",
                "Bold, Italic and Bold Italic faces"],
    "trebuchet" => ["Trebuchet MS Regular, Bold, Italic and Bold Italic faces"],
    "dejavu" => ["DejaVu Sans Regular, Bold, Oblique and Bold Oblique, in",
                 "design units of a 2048-unit em"],
    "times" => ["Times New Roman Regular, Bold, Italic and Bold Italic faces"],
  }.freeze

  # Reads one face with fontisan: advances and kerning pairs in design units.
  class Face
    attr_reader :advances, :raw_advances, :kerning, :units_per_em

    def initialize(path, ranges)
      require "fontisan"
      @font = Fontisan::FontLoader.load(path, mode: :full)
      @metrics = Fontisan::MetricsCalculator.new(@font)
      @units_per_em = @metrics.units_per_em
      @advances, @raw_advances, cp_to_gid = read_advances(ranges)
      @kerning = read_kerning(cp_to_gid)
    end

    private

    def read_advances(ranges)
      cmap = @font.table("cmap").unicode_mappings
      advances = {}
      raw = {}
      cps = {}
      ranges.each do |range|
        range.each do |codepoint|
          add_codepoint(codepoint, cmap, advances, raw, cps)
        end
      end
      [advances, raw, cps]
    end

    def add_codepoint(codepoint, cmap, advances, raw, cps)
      gid = cmap[codepoint]
      return if gid.nil? || gid.zero?

      width = @metrics.glyph_width(gid)
      return if width.nil?

      raw[codepoint] = width
      advances[codepoint] = (width * 1000.0 / @units_per_em).round
      cps[codepoint] = gid
    end

    def read_kerning(cp_to_gid)
      gid_to_cps = gid_cps(cp_to_gid)
      pairs = gpos_pairs(gid_to_cps)
      return pairs unless pairs.empty?

      raw = @font.table_data["kern"]
      raw ? legacy_pairs(raw, gid_to_cps) : {}
    end

    def gid_cps(cp_to_gid)
      cp_to_gid.each_with_object(Hash.new do |h, k|
        h[k] = []
      end) do |(cp, gid), map|
        map[gid] << cp
      end
    end

    def gpos_pairs(gid_to_cps)
      gpos = @font.table("GPOS")
      return {} unless gpos && @font.table_data["GDEF"]

      count = @font.table("maxp").num_glyphs.to_i
      kp = gpos.kern_pairs(gdef: @font.table_data["GDEF"], glyph_count: count)
      expand_pairs(kp.each, gid_to_cps)
    rescue StandardError => e
      warn "GPOS kerning unavailable: #{e.class}: #{e.message}"
      {}
    end

    def expand_pairs(enum, gid_to_cps)
      enum.each_with_object({}) do |((left, right), value), out|
        add_pair(out, left, right, value, gid_to_cps) unless value.zero?
      end
    end

    def add_pair(out, left, right, value, gid_to_cps)
      (gid_to_cps[left] || []).each do |cl|
        (gid_to_cps[right] || []).each do |cr|
          out[(cl << 16) | cr] = value
        end
      end
    end

    def legacy_pairs(raw, gid_to_cps)
      subtables(raw).each_with_object({}) do |(body, coverage), out|
        parse_kern_subtable(body, coverage, gid_to_cps, out)
      end
    end

    def subtables(raw)
      return [] if raw.nil? || raw.bytesize < 4

      _version, count = raw.unpack("nn")
      slice_tables(raw, 4, count.to_i)
    end

    def slice_tables(raw, offset, count)
      Array.new(count) do
        table, coverage, new_offset = next_table(raw, offset)
        offset = new_offset
        [table, coverage]
      end
    end

    def next_table(raw, offset)
      _v, length, coverage = raw.byteslice(offset, 6).unpack("nnn")
      [raw.byteslice(offset, length.to_i), coverage, offset + length.to_i]
    end

    def parse_kern_subtable(body, coverage, gid_to_cps, out)
      return unless (coverage >> 8).zero? && coverage.allbits?(1)

      n_pairs = body.byteslice(6, 2).unpack1("n").to_i
      n_pairs.times { |i| add_kern_pair(body, i, gid_to_cps, out) }
    end

    def add_kern_pair(body, index, gid_to_cps, out)
      left, right, value = kern_entry(body, index)
      return unless value

      accumulate_pair(out, left, right, value, gid_to_cps)
    end

    def kern_entry(body, index)
      left, right, value = body.byteslice(14 + (index * 6), 6).unpack("nnn")
      value -= 65_536 if value >= 32_768
      return nil if value.zero?

      [left, right, value]
    end

    def accumulate_pair(out, left, right, value, gid_to_cps)
      return unless gid_to_cps.key?(left) && gid_to_cps.key?(right)

      gid_to_cps[left].each do |cl|
        gid_to_cps[right].each do |cr|
          key = (cl << 16) | cr
          out[key] = out.fetch(key, 0) + value
        end
      end
    end
  end

  module_function

  def run(root = File.expand_path("..", __dir__))
    dir = File.join(root, "lib", "etassia", "text_measurement")
    FAMILIES.each do |family, (adv, kern, sources)|
      generate_family(dir, family, adv, kern, sources)
    end
  end

  def generate_family(dir, family, advances_file, kerning_file, sources)
    ranges = ranges_for(family)
    faces, kerning = build_faces(family, sources, ranges)
    write_file(File.join(dir, advances_file), advances_source(family, faces))
    write_file(File.join(dir, kerning_file), kerning_source(family, kerning))
    puts "wrote #{advances_file} and #{kerning_file}"
  end

  def ranges_for(family)
    return TIMES_RANGES if family == "times"
    return RANGES if family == "arial"

    LATIN_RANGES
  end

  def build_faces(family, sources, ranges)
    sources.each_with_object([{}, {}]) do |(name, rel), (faces, kerning)|
      face = Face.new(resolve(rel), ranges)
      faces[name] = face_advances(family, face, name, ranges)
      kerning[name] = face.kerning
    end
  end

  def face_advances(family, face, name, ranges)
    return face.raw_advances if family == "dejavu"
    return face.advances unless family == "arial"

    reference = Face.new(resolve(ARIAL_REFERENCE.fetch(name)), ranges)
    kept, disagreements = cross_check(face, reference)
    warn_disagreements(name, disagreements) unless disagreements.empty?
    kept
  end

  def warn_disagreements(name, disagreements)
    warn "Arial #{name}: dropped #{disagreements.size} on Arial disagreement"
  end

  def cross_check(source, reference)
    kept = {}
    disagreements = []
    source.advances.each do |cp, value|
      record_advance(cp, value, reference, kept, disagreements)
    end
    [kept, disagreements]
  end

  def record_advance(codepoint, value, reference, kept, disagreements)
    ref = reference.advances[codepoint]
    if disagree?(value, ref)
      disagreements << [codepoint, value, ref]
    else
      kept[codepoint] = value
    end
  end

  def disagree?(value, reference)
    !reference.nil? && (reference - value).abs > TOLERANCE
  end

  def fontist_root
    File.join(ENV.fetch("FONTIST_PATH", File.expand_path("~/.fontist")),
              "fonts")
  end

  def resolve(path)
    file = File.join(fontist_root, path)
    abort "missing pinned font #{file}" unless File.file?(file)

    actual = Digest::SHA256.file(file).hexdigest
    expected = FONT_DIGESTS.fetch(path)
    abort "pinned font digest mismatch for #{path}: #{actual}" unless
      actual == expected
    file
  end

  def const_name(name)
    name.gsub(/([a-z])([A-Z])/, '\1_\2').upcase
  end

  def family_module(family)
    return "DejaVu" if family == "dejavu"

    family[0].upcase + family[1..]
  end

  def advances_source(family, faces)
    [advances_header(family), advances_parser(family),
     advances_tables(family, faces), "    end\n  end\nend\n"].join
  end

  def advances_header(family)
    note = HEADERS.fetch(family)
    <<~RUBY
      # frozen_string_literal: true

      # GENERATED by scripts/generate_font_metrics.rb; do not edit by hand.
      #
      # Horizontal advance widths of the pinned faces:
      # #{note[0]}
      # #{note[1]}.
      # Values are per-mille em, read from hmtx through fontisan from the
      # pinned fonts listed in scripts/generate_font_metrics.rb. Advances are
      # numeric facts about a glyph, not a copy of any font.
      module Etassia
        class TextMeasurement
          module #{family_module(family)}Advances
    RUBY
  end

  def advances_parser(family)
    family == "dejavu" ? dejavu_parser : parse_table_parser
  end

  def dejavu_parser
    body = <<~RUBY
      UNITS_PER_EM = 2048.0

      def self.parse(data)
        codepoint = 0
        table = {}
        data.each_line { |line| codepoint = parse_line(line, codepoint, table) }
        table.freeze
      end

      def self.parse_line(line, codepoint, table)
        start, values = split(line)
        codepoint = start.delete_prefix("U+").to_i(16) if start
        values.split.each do |value|
          table[codepoint] = value.to_i * 1000 / UNITS_PER_EM
          codepoint += 1
        end
        codepoint
      end

      def self.split(line)
        line.include?(":") ? line.split(":", 2) : [nil, line]
      end
      private_class_method :parse, :split, :parse_line
    RUBY
    indent_body(body)
  end

  def parse_table_parser
    body = <<~RUBY
      def self.parse_table(data)
        codepoint = 0
        data.each_line.with_object({}) do |line, table|
          start, values = line.include?(":") ? line.split(":", 2) : [nil, line]
          codepoint = start.delete_prefix("U+").to_i(16) if start
          values.split.each do |value|
            table[codepoint] = value.to_i
            codepoint += 1
          end
        end.freeze
      end
      private_class_method :parse_table
    RUBY
    indent_body(body)
  end

  def advances_tables(family, faces)
    faces.map { |name, table| advance_table(family, name, table) }.join
  end

  def advance_table(family, name, table)
    data_const, table_const = advance_constants(family, name)
    ["\n      #{data_const} = <<~RUNS\n", data_lines(table),
     "      RUNS\n", advance_parse(family, data_const, table_const)].join
  end

  def advance_constants(family, name)
    return ["#{const_name(name)}_DATA", const_name(name)] if
      family == "dejavu" || name != "Regular"

    %w[DATA TABLE]
  end

  def advance_parse(family, data_const, table_const)
    return "      #{table_const} = parse(#{data_const})\n" if
      family == "dejavu"
    return "      TABLE = parse_table(DATA)\n" if table_const == "TABLE"

    "      #{table_const} = parse_table(#{data_const})\n"
  end

  def data_lines(table)
    consecutive_runs(table).flat_map do |start, values|
      values.each_slice(16).with_index.map do |slice, index|
        marker = index.zero? ? format("U+%04X: ", start) : ""
        "        #{marker}#{slice.join(' ')}\n"
      end
    end.join
  end

  def consecutive_runs(table)
    runs = []
    table.sort.each do |cp, value|
      append_run(runs, cp, value)
    end
    runs
  end

  def append_run(runs, codepoint, value)
    if runs.last && runs.last[0] + runs.last[1].length == codepoint
      runs.last[1] << value
    else
      runs << [codepoint, [value]]
    end
  end

  def kerning_source(family, faces)
    module_name = if family == "trebuchet"
                    "TrebuchetKerning"
                  else
                    "#{family_module(family)}Kerning"
                  end
    [kerning_header(family, module_name), kerning_parser,
     kerning_tables(faces), kerning_footer(family),
     "    end\n  end\nend\n"].join
  end

  def kerning_header(family, module_name)
    <<~RUBY
      # frozen_string_literal: true

      # GENERATED by scripts/generate_font_metrics.rb; do not edit by hand.
      #
      # GPOS/kern pair adjustments in design units for #{family} faces.
      # Pairs are keyed by the two codepoints as a String. Units are scaled by
      # UNITS_PER_EM when widths are measured; numeric facts only, no glyphs.
      module Etassia
        class TextMeasurement
          module #{module_name}
            UNITS_PER_EM = 2048

    RUBY
  end

  def kerning_parser
    body = <<~RUBY
      def self.parse_pairs(data)
        data.each_line.with_object({}) do |line, table|
          marker, values = line.split(":", 2)
          left = marker.delete_prefix("U+").to_i(16)
          values.split.each_slice(2) do |right, value|
            table[pair(left, right)] = value.to_i
          end
        end.freeze
      end

      def self.pair(left, right)
        left.chr(Encoding::UTF_8) + right.to_i(16).chr(Encoding::UTF_8)
      end
      private_class_method :parse_pairs, :pair
    RUBY
    indent_body(body)
  end

  def kerning_tables(faces)
    faces.map { |name, table| kerning_table(name, table) }.join
  end

  def kerning_table(name, table)
    const = name == "Regular" ? "PAIRS" : "#{const_name(name)}_PAIRS"
    ["\n      #{const}_DATA = <<~RUNS\n", kerning_data(table),
     "      RUNS\n", "      #{const} = parse_pairs(#{const}_DATA)\n"].join
  end

  def kerning_data(table)
    table.group_by { |key, _| key >> 16 }.sort.flat_map do |left, pairs|
      kerning_group(left, pairs)
    end.join
  end

  def kerning_group(left, pairs)
    pairs.sort_by { |key, _| key & 0xFFFF }.each_slice(4).map do |slice|
      entries = slice.map { |key, value| kerning_entry(key, value) }
      format("        U+%<left>04X: %<entries>s\n",
             left: left, entries: entries.join(" "))
    end
  end

  def kerning_entry(key, value)
    format("%<right>04X %<value>d", right: key & 0xFFFF, value: value)
  end

  def indent_body(body)
    body.gsub(/^(?=.)/, "      ")
  end

  def kerning_footer(family)
    return "" unless family == "trebuchet"

    body = <<~RUBY
      REGULAR = PAIRS

      module_function

      def adjustment(text, font_size:)
        units = text.each_char.each_cons(2).sum do |pair|
          PAIRS.fetch(pair.join, 0)
        end
        units * font_size / UNITS_PER_EM
      end
    RUBY
    "\n#{indent_body(body)}"
  end

  def write_file(path, content)
    tmp = "#{path}.tmp"
    File.write(tmp, content)
    File.rename(tmp, path)
  end
end

GenerateFontMetrics.run if __FILE__ == $PROGRAM_NAME
