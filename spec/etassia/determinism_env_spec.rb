# frozen_string_literal: true

# rubocop:disable Layout/LineLength, RSpec/DescribeClass, RSpec/ExampleLength

require "open3"
require "rbconfig"
require "tmpdir"
require "spec_helper"

RSpec.describe "Etassia determinism matrix" do
  it "renders byte-identical SVG under timezone and locale changes" do
    lib = File.expand_path("../../lib", __dir__)
    script = 'require "etassia"; print Etassia.render("flowchart TD\\n  A --> B\\n")'
    envs = [
      { "TZ" => "UTC", "LANG" => "C", "LC_ALL" => "C" },
      { "TZ" => "Pacific/Auckland", "LANG" => "en_US.UTF-8",
        "LC_ALL" => "en_US.UTF-8" },
    ]
    outputs = envs.map do |env|
      Dir.mktmpdir do |dir|
        out, err, status = Open3.capture3(
          env, RbConfig.ruby, "-I", lib, "-e", script, chdir: dir
        )
        raise "render failed: #{err}" unless status.success?

        out.b
      end
    end

    expect(outputs.uniq.length).to eq(1)
  end
end
# rubocop:enable Layout/LineLength, RSpec/DescribeClass, RSpec/ExampleLength
