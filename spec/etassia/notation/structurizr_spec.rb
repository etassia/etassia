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

  describe "translator coverage" do
    def translate(source)
      described_class::Translator.new(source).translate
    end

    it "returns false from claims? when conversion raises" do
      broken = Class.new(String) do
        def b
          raise "boom"
        end
      end.new("workspace {}")

      expect(described_class.claims?(broken)).to be(false)
    end

    it "raises ParseError for malformed DSL input" do
      [
        "not a workspace",
        "workspace",
        "workspace {\n  model {\n",
        "workspace { \"unterminated }",
        "workspace { /* unterminated }",
        "workspace { model { r = a b } }",
        "workspace { model { r = -> b } }",
        "workspace {\n  model {\n    a = person \"A\"\n    a ->\n  }\n}",
        "workspace { model { } } trailing",
        "workspace { model { bogus",
        "workspace { unknown",
        "workspace { !components {",
        "workspace { model { r =",
        "workspace { model { r = a",
        "workspace {\n  model {\n    a = person \"A\"\n    a ->",
        "workspace { views { systemLandscape { bogus",
        "workspace {\n  model { a = person \"A\" }\n  views {\n    dynamic a {\n      ->",
      ].each do |source|
        expect { translate(source) }
          .to raise_error(Etassia::Parser::ParseError)
      end
    end

    it "tokenizes comments, escapes, punctuation and relation expressions" do
      source = <<~'DSL'
        # leading comment
        // another comment
        workspace "W" /* block
        comment */ {
          model {
            a = person "Line\nTab\tReturn\rQuote\"Back\\Unknown\q" "Desc, with, commas"
            b = softwareSystem "B"
            c = person "C", "Desc";
            r = a -/> b "ignored"
            r2 = a -> b "uses" "tech" "tag1,tag2"
            n1 = person "NoSpace"
            n2 = person "Comment"
            n1->n2 "nospace"
            n1/*inline*//>n2 "comment"
            m = person "M" "multi
            line"
            a -> b "with block" { tags "x" } // inline comment
          }
          views {
            systemLandscape {
              include *
            }
          }
        }
      DSL
      out = translate(source)

      expect(out).to include("C4Context", 'Person(a, "Line', 'Rel(a, b, "uses", "tech")')
      expect(out).to include('Person(c, "C", "Desc")')
    end

    it "parses model directives, groups, elements and property setters" do
      source = <<~DSL
        workspace "W" "Desc" {
          styles {
            element "Person" {
              shape Person
            }
          }
          configuration {
          }
          unknownTop foo
          "stray"
          model {
            !impliedrelationships
            !const foo bar baz
            !docs docs
            !adrs adrs
            !decisions decisions
            group "RootGroup"
            person "User"
            person "User"
            user = person "User"
            ext = softwareSystem "Ext" "Desc" "External"
            dbsys = softwareSystem "Database" "Desc" "Database" "External"
            dbsys2 = softwareSystem "Database2" "Desc" "Database"
            extPerson = person "ExtPerson" "Desc" "External"
            custom = element "Custom" "Desc" "Tech"
            si = softwareSystemInstance missingInstance
            sys = softwareSystem "System" "Desc" {
              api = container "API" "Desc" "Ruby" "Queue"
              api2 = container "API" "Desc" "PostgreSQL" {
                name "Renamed"
                description "New Desc"
                technology "New Tech"
                tag "TagA", "TagB"
                tags "TagC"
                url "https://example.com"
                healthcheck "ok"
                bogus "ignored"
                -> api "back"
              }
              group "NoBlock"
              group "NoBlock"
              group "Empty" {
                group "Inner" {
                  comp = component "Comp" "Desc" "Tech"
                }
              }
              named = group "Named" {
                inside = component "Inside"
              }
              r = api -/> api2 "ignored"
              rel = user -> sys "Uses"
              api -> outside "missing target"
              this -> inside "uses this"
              user -> this "uses this too"
            }
            deploymentEnvironment "LiveEnv" {
              name "Updated Env"
              deploymentGroup "DG" {
                infrastructureNode "Node"
              }
            }
            person "!!!"
            "stray-model"
            modelUnknown foo
            viewsUnknown foo
            user -> sys "Uses"
            user -> ext "Ext"
            user -> dbsys "db"
            user -> custom "custom"
          }
          views {
            systemLandscape {
              include *
            }
          }
        }
      DSL
      out = translate(source)

      expect(out).to include("C4Context", 'Person(user, "User", "")')
      expect(out).to include('SystemDb_Ext(dbsys, "Database", "Desc")')
      expect(out).to include('SystemDb(dbsys2, "Database2", "Desc")')
      expect(out).to include('System_Ext(ext, "Ext", "Desc")')
      expect(out).to include('Person_Ext(extPerson, "ExtPerson", "Desc")')
      expect(out).to include("Component(custom,")
    end

    it "skips unknown workspace statements at a closing brace and leading components blocks" do
      simple = translate("workspace { unknown }")
      leading = translate(<<~DSL)
        !components {
          component "Ignored"
        }
        workspace {
          model {
            user = person "User"
          }
          views {
            systemLandscape {
              include *
            }
          }
        }
      DSL

      expect(simple).to include("C4Context")
      expect(leading).to include('Person(user, "User", "")')
    end

    it "handles element references, ambiguous names and hierarchical scopes" do
      source = <<~DSL
        !identifiers hierarchical
        workspace {
          model {
            user = person "User"
            sys = softwareSystem "System" {
              api = container "API"
              only = container "Only"
            }
            other = softwareSystem "Other" {
              api = container "API"
            }
            user -> api "ambiguous"
          }
          views {
            systemLandscape {
              include api
              include only
              include user
            }
          }
        }
      DSL
      out = translate(source)

      expect(out).to include("C4Context", 'Person(user, "User", "")')
    end

    it "covers view kinds, include and exclude forms" do
      source = <<~DSL
        workspace "W" "Desc" {
          model {
            user = person "User" "Desc" "External"
            sys = softwareSystem "System" "Desc" {
              api = container "API" "Desc" "Ruby" "Queue"
              db = container "DB" "Desc" "PostgreSQL"
              comp = component "Comp" "Desc" "Tech"
              api -> db "Reads"
            }
            custom = element "Custom" "Desc" "Tech" "External"
            enterprise "Corp" {
              group "CorpGroup" {
                corpSys = softwareSystem "CorpSys"
              }
            }
            named = group "Named" {
              gsys = softwareSystem "GroupSystem"
            }
          }
          views {
            systemLandscape "Land" "Landscape desc" "Extra" {
              "stray"
              title "T"
              description "D"
              include
              include *
              include *?
              include "element==person"
              include "element==softwareSystem"
              include "element==container"
              include "element==component"
              include "element==custom"
              include "element==unknown"
              include "tag==External"
              include missing
              include named
              include corpGroup
              include enterprise
              exclude missing
              exclude named
              exclude user
              exclude *
              styles {}
              properties {}
              animation {}
              theme default
              render default
              bogus statement
            }
            systemContext sys "Ctx" "Desc" { include * }
            systemContext { include * }
            container sys "Containers" { include * }
            component sys.api "Components" { include * }
            dynamic sys "Dyn" {
              -> api "dangling"
              user -> api "uses"
              user -> this "self"
            }
            deployment sys "Live" "Prod" "Deploy" "Extra" { include * }
            deployment sys "Live" { include * }
            deployment { include * }
            filtered sys include person { include * }
            image "diag.png" { include * }
            custom { include * }
            !impliedrelationships
            unknownView line
            "strayview"
            styles {}
          }
        }
      DSL
      out = translate(source)

      expect(out).to include("C4Context", "title Extra")
    end

    it "covers alias collisions and container queue plus database rendering" do
      source = <<~DSL
        workspace {
          model {
            a-b = person "AB"
            a_b = person "AB2"
            1thing = person "Digit"
            sys = softwareSystem "System" {
              q = container "Queue" "Desc" "Tech" "Queue"
              d1 = container "D1" "Desc" "PostgreSQL"
              d2 = container "D2" "Desc" "MySQL"
              api = container "API" "Desc" "Ruby"
              api -> d1 "Reads"
            }
            sys -> q "has"
          }
          views {
            container sys {
              include *
              include a-b
              include a_b
              include 1thing
            }
          }
        }
      DSL
      out = translate(source)

      expect(out).to include("a_b", "a_b_2")
      expect(out).to include("ContainerQueue(q,", "ContainerDb(d1,", "ContainerDb(d2,")
    end

    it "covers missing scopes, greedy flags, dynamic views and title fallbacks" do
      sources = [
        "workspace {\n  model { user = person \"User\" }\n  views {\n    systemContext { include * }\n  }\n}\n",
        "workspace {\n  model { user = person \"User\" }\n  views {\n    container missing { include * }\n  }\n}\n",
        "workspace {\n  model { user = person \"User\" }\n  views {\n    component missing { include * }\n  }\n}\n",
        "workspace {\n  model { sys = softwareSystem \"S\" { api = container \"API\" } }\n  views {\n    container sys { include *? }\n  }\n}\n",
        "workspace {\n  model {\n    sys = softwareSystem \"S\" {\n      api = container \"API\" {\n        comp = component \"C\"\n      }\n    }\n  }\n  views {\n    component api { include *? }\n  }\n}\n",
        "workspace {\n  model { user = person \"User\" }\n  views {\n    dynamic { include * }\n  }\n}\n",
        "workspace {\n  model {\n    sys = softwareSystem \"S\" {\n      api = container \"API\"\n      grp = group \"G\" { }\n    }\n  }\n  views {\n    dynamic sys {\n      grp -> api \"from group\"\n    }\n  }\n}\n",
        "workspace {\n  model {\n    user = person \"User\"\n    sys = softwareSystem \"Sys\" {\n      api = container \"API\"\n    }\n    user -> api \"uses\"\n  }\n  views {\n    systemContext user { include * }\n  }\n}\n",
        "workspace \"W\" {\n  model { user = person \"User\" }\n  views {\n    systemLandscape \"K\" \"Extra\" \" \" { include * }\n  }\n}\n",
      ]
      sources.each do |source|
        expect { translate(source) }.not_to raise_error
      end
      out = translate(sources[5])
      expect(out).to include("C4Dynamic")
    end

    it "covers directive variants and unknown directives" do
      source = <<~DSL
        !unknown foo
        !identifiers
        !const
        !const name
        !components
        workspace {
          model {
            user = person "User"
          }
          views {
            systemLandscape {
              include *
            }
          }
        }
      DSL
      out = translate(source)

      expect(out).to include('Person(user, "User", "")')
    end

    it "covers enterprise boundary, custom elements and default container views" do
      source = <<~DSL
        workspace {
          model {
            user = person "User"
            enterprise "Corp" {
              sys = softwareSystem "System" {
                api = container "API" "Desc" "Ruby"
                api -> db "Reads"
              }
              db = softwareSystem "DB" "Desc" "Database"
            }
            user -> sys "Uses"
          }
          views {
            systemContext sys {
              include *
            }
          }
        }
      DSL
      out = translate(source)

      expect(out).to include('System(sys, "System", "")', "Enterprise_Boundary(")
    end
  end
end
# rubocop:enable Layout/LineLength, Metrics, RSpec/ExampleLength, RSpec/MultipleExpectations
