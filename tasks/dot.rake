# frozen_string_literal: true

namespace :dot do
  desc "Regenerate Graphviz 16.1.3 golden SVGs for DOT fidelity fixtures"
  task :golden do
    ruby "scripts/dot_fixture_golden.rb"
  end

  desc "Verify DOT fidelity fixture provenance and golden hashes"
  task :check do
    ruby "scripts/dot_fixture_golden.rb", "--check"
  end
end
