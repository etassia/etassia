# frozen_string_literal: true

require "spec_helper"

RSpec.describe Etassia::LutamlDiagnostics do
  it "does nothing when the diagnostics module is already loaded" do
    expect(described_class.preload).to be_nil
  end
end
