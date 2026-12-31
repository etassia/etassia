# frozen_string_literal: true

# rubocop:disable RSpec/DescribeClass

require "spec_helper"
require "etassia/notation/plantuml"

RSpec.describe "PlantUML Python preprocessor" do
  include_context "with an isolated notation registry"

  before do
    next if Etassia::Notation.ids.include?(:plantuml)

    Etassia::Notation.register(Etassia::Notation::PlantUML)
  end

  it "rejects !python with a clear pipeline error" do
    src = "@startuml\n!python\nprint('x')\n@enduml\n"

    expect { Etassia.render(src, notation: :plantuml) }
      .to raise_error(Etassia::Engine::PipelineError, /Python preprocessor/)
  end

  it "rejects !{...} expressions" do
    src = "@startuml\nAlice -> Bob : !{1 + 1}\n@enduml\n"

    expect { Etassia.render(src, notation: :plantuml) }
      .to raise_error(Etassia::Engine::PipelineError, /Python preprocessor/)
  end

  it "leaves ordinary PlantUML sources renderable" do
    src = "@startuml\nAlice -> Bob : hi\n@enduml\n"
    expect(Etassia.render(src, notation: :plantuml)).to include("<svg")
  end
end
# rubocop:enable RSpec/DescribeClass
