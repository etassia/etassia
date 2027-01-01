# frozen_string_literal: true

# rubocop:disable Layout/LineLength, Metrics, RSpec/ExampleLength, RSpec/MultipleExpectations
require "spec_helper"

RSpec.describe Etassia::Notation::Structurizr do
  let(:context_source) do
    <<~DSL
      workspace "Bank" "A bank workspace" {
        model {
          user = person "User" "A customer"
          bank = softwareSystem "Bank" "Core banking" {
            api = container "API" "Public API" "Java"
            db = container "Database" "Stores data" "PostgreSQL" "Database"
            api -> db "Reads"
          }
          user -> bank "Uses"

          live = deploymentEnvironment "Live" {
            deploymentNode "Server" {
              apiInstance = containerInstance api
            }
          }
        }

        views {
          systemContext bank "Context" "Bank context" {
            include *
            autoLayout
          }
          container bank "Containers" {
            include *
          }
          styles {
            element "Person" {
              shape Person
            }
          }
        }
      }
    DSL
  end

  it "claims workspace sources and rejects others" do
    expect([described_class.claims?(context_source),
            described_class.claims?("flowchart TD\n  A --> B"),
            described_class.claims?(nil)]).to eq([true, false, false])
  end

  it "translates a system context view to Mermaid C4" do
    out = described_class::Translator.new(context_source).translate

    expect(out).to include("C4Context", "title Bank context")
    expect(out).to include('Person(user, "User", "A customer")')
    expect(out).to include('System(bank, "Bank", "Core banking")')
    expect(out).not_to include("Container(api")
    expect(out).to include('Rel(user, bank, "Uses", "")')
  end

  it "renders workspace source to SVG through the C4 engine" do
    svg = Etassia.render(context_source, notation: :structurizr)

    expect(svg).to include("<svg", "Bank context", "User", "Bank")
  end

  it "renders a container view with system and group boundaries" do
    source = <<~DSL
      workspace {
        model {
          system = softwareSystem "System" {
            group "Services" {
              api = container "API" "The API" "Ruby"
              db = container "DB" "The DB" "PostgreSQL"
            }
            api -> db "Reads"
          }
        }
        views {
          container system {
            include *
          }
        }
      }
    DSL
    out = described_class::Translator.new(source).translate
    svg = Etassia.render(source, notation: :structurizr)

    expect(out).to include('System_Boundary(system, "System")',
                           'Boundary(services, "Services")',
                           'Container(api, "API", "Ruby", "The API")')
    expect(svg).to include("<svg", "Services", "API", "DB")
  end

  it "supports hierarchical identifiers, this and component views" do
    source = <<~DSL
      workspace {
        !identifiers hierarchical
        model {
          employee = person "Employee"
          system = softwareSystem "System" {
            application = container "Application" {
              controller = component "Controller" "Handles requests" "Ruby"
              service = component "Service"
              controller -> service "Calls"
              employee -> controller "Uses"
            }
          }
        }
        views {
          component system.application {
            include *
          }
        }
      }
    DSL
    out = described_class::Translator.new(source).translate

    expect(out).to include("C4Component",
                           'Boundary(system_application, "Application")',
                           'Component(system_application_controller, "Controller", "Ruby", "Handles requests")',
                           'Rel(employee, system_application_controller, "Uses", "")')
  end

  it "renders a dynamic view with ordered relationships" do
    source = <<~DSL
      workspace {
        model {
          user = person "User"
          system = softwareSystem "System" {
            api = container "API"
            db = container "Database"
            api -> db "Queries"
          }
          user -> api "Signs in"
        }
        views {
          dynamic system {
            user -> api "Signs in"
            api -> db "Queries"
            autoLayout
          }
        }
      }
    DSL
    out = described_class::Translator.new(source).translate

    expect(out).to include("C4Dynamic")
    expect(out.index('Rel(user, api, "Signs in", "")')).to be < out.index('Rel(api, db, "Queries", "")')
  end

  it "reports unsupported include directives clearly" do
    source = <<~DSL
      workspace {
        !include other.dsl
        model {
          user = person "User"
        }
      }
    DSL

    expect { described_class::Translator.new(source).translate }
      .to raise_error(Etassia::Parser::ParseError, /!include is not supported/)
  end

  it "raises DiagramTypeError for a non-Structurizr source" do
    expect { described_class.parse("flowchart TD\n  A --> B") }
      .to raise_error(Etassia::Engine::DiagramTypeError)
  end
end
# rubocop:enable Layout/LineLength, Metrics, RSpec/ExampleLength, RSpec/MultipleExpectations
