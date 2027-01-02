# Changelog

All releasable changes to Etassia are recorded here. The contract each version
number makes is in [VERSIONING.md](VERSIONING.md).

## Format

- Sections are `## [Unreleased]` first, then `## [X.Y.Z] - YYYY-MM-DD`, newest
  first.
- Inside a section, bullets sit under `### Added`, `### Changed`,
  `### Deprecated`, `### Removed`, `### Fixed` or `### Security`.
- A change is releasable when it alters what a user of `Etassia.render`,
  `Engine#render` or the CLI can observe. Refactors, specs and CI are not
  entries.
- **Releasable version**: the release preflight
  (`scripts/check_changelog.rb <next_version>`) passes only when a dated
  `## [X.Y.Z]` section exists for the version in `lib/etassia/version.rb` and
  holds at least one bullet under a category above. Before dispatching a
  release, a Release PR renames `[Unreleased]` to `[X.Y.Z] - date`, adds a
  fresh empty `[Unreleased]`, and sets `lib/etassia/version.rb` to `X.Y.Z`.
  The release workflow publishes that version; it never bumps it.

## [Unreleased]

## [0.3.8] - 2027-01-02

### Changed

- Platform builds of the `etassia` gem now bundle the Rust native engine and `Etassia::Native`; the separate `etassia-native` gem is retired. The pure-Ruby source gem falls back to the Ruby reference pipeline when no native library is present, and `ETASSIA_NATIVE_LIB` still selects a locally built library.

## [0.3.7] - 2027-01-02

### Changed

- `benchmark:compare` and `benchmark:quick` now compare against pinned Mermaid 13.0.0 through its deterministic, DOM-free Node API instead of mermaid-cli/Chromium, and record warm median/p95, fresh-process startup, deterministic batch throughput and peak RSS; the generated report and JSON are dated single-machine snapshots.

## [0.1.6] - 2027-01-02

### Added

- D2 0.12 notation: shapes, containers, connections and chains, labels,
  quoted keys, classes, styles, directions, sql-table fields, sequence layout
  and `d2-config` accessibility metadata, rendered through the deterministic
  flowchart and sequence engines.
- Structurizr DSL notation: workspace/model/views the system landscape,
  system context, container, component and dynamic views translated to
  deterministic C4 output, including groups, boundaries, include/exclude and
  hierarchical identifiers.
- Golden corpus extended to 1,950 cases with six D2 and five Structurizr
  byte-parity cases shared with the Rust engine and bindings.

### Changed

- Text measurement now uses real font metrics: hmtx advance widths and
  GPOS/kern kerning tables extracted from pinned font files for Arial
  (Liberation Sans), Trebuchet MS, DejaVu Sans and Times New Roman in Regular,
  Bold, Italic and Bold Italic faces. Kerning applies by default for Arial,
  Trebuchet and Times; DejaVu defaults to unkerned for PlantUML JAR parity and
  accepts `kerning: true`. Layout callers follow the shared metrics without
  duplicate manual kerning, and layout parity has been re-measured against
  the real-font output.

## [0.1.5] - 2027-01-01

### Added

- Graphviz DOT fidelity: nested and labeled subgraph clusters, HTML-like
  table labels with named/numeric entity decoding and line breaks, and
  combined tail/center/head edge labels.

### Changed

- `Etassia::Dim` speaks DIM 0.2 and reads DIM 0.1 documents unchanged:
  node formations (`shape`, `stroke`, `bars`, `frame`, `divider`), edge
  formations (`line`, `ends`), positioned `labels`, `link`, document
  `title`/`description`, and the DIM 0.1 drift fixes (node `children`,
  `ports`, `x`/`y`; edge `layoutOptions`, `sections`). `etassia render
  --dump-dim` emits DIM 0.2, and the version triple reports document `0.2`.

## [0.1.4] - 2027-01-01

### Added

- Mermaid init directives: `theme` (including Mermaid 13 aliases), `fontFamily`,
  `themeVariables` color overrides, and frontmatter `config.theme`.
- Graphviz DOT notation: common digraph/graph subset including HTML-like labels,
  node ports, `rank=same` blocks and simple subgraph flattening.
- `etassia-mcp` stdio server and GitHub Action render/verify script.
- DIM conformance examples for JSON Schema, UML class, EXPRESS and C4 views.

### Fixed

- PlantUML Python preprocessor constructs (`!python` / `!{...}`) now raise a
  clear pipeline error.

## [0.1.3] - 2026-12-31

### Added

- SVG documents carry accessible metadata: every root has `role="img"`, and
  Mermaid `accTitle` / `accDescr` statements emit `aria-labelledby` /
  `aria-describedby` with `<title>` and `<desc>` children matched to
  Mermaid's normalisation.
- Flowchart `click` URL actions and class `link` / `click href` statements
  render `<a href>` anchors around the target node, with tooltip, target and
  `rel` handling.
- PlantUML ledger cohorts cover entity, network, object and ebnf diagrams.

### Fixed

- ER diagrams accept entity aliases, class assignments, inline styles and
  `u`/MD_PARENT cardinality markers; class diagrams accept lollipop `()`
  ends; radar accepts hyphenated axis and curve ids.
- The bundled native parser grammar is re-synced with parsanol 1.8.37.0 and
  the combined ER/radar grammar rules.
- Rendering in a process whose default external encoding is not UTF-8 (for
  example under `ruby -EEUC-JP`) no longer raises
  `Encoding::InvalidByteSequenceError` when lutaml 0.12.60 and later loads
  its diagnostics profile.

## [0.1.2] - 2026-12-26

### Added

- `Etassia.render` uses the Rust runtime of the optional `etassia-native` gem
  when it is installed, with the same SVG bytes, and renders in Ruby when it
  is missing or cannot answer. `ETASSIA_RUNTIME=auto|ruby|rust` selects it.
- PlantUML `!include FILE[!SELECTOR]`, `!includesub FILE!NAME` and
  `!startsub`/`!endsub` are expanded. Files are read beside the source's
  `path:` (or `base_dir:`) and then in `include_path:` or
  `PLANTUML_INCLUDE_PATH`, never outside those directories. A file that cannot
  be read raises `Etassia::Notation::PlantUML::Include::Error`.

### Changed

- Etassia now requires Ruby 3.3 or newer and elkrb `~> 2.0`. elkrb 2 itself
  requires Ruby 3.3.

## [0.1.1] - 2026-12-12

### Changed

- Etassia depends on `lutaml` `~> 0.12.0` instead of the retired
  `lutaml-model` `~> 0.8.x`.
- Rendered SVG writes an integral Float with its trailing `.0`: a bent
  link carries `stroke-width="4.0"` and a class box `height="48.0"`,
  while a value that stays an Integer keeps its bare spelling, so a
  straight link still carries `stroke-width="4"`.

## [0.2.0] - 2026-10-16

### Added

- Added a notation registry, API notation selection, and CLI `--notation` /
  repeatable `--require` options for loading notation plugins.
- Added bundled PlantUML class and sequence rendering, available by loading
  `etassia/notation/plantuml`.
- Added `today:` for reproducible date-sensitive rendering and
  `layout_engine:` for selecting the supported layout placement.

### Changed

- Etassia now requires Ruby 3.2 or newer, elkrb `~> 1.0`, lutaml-model
  `~> 0.8.0`, kramdown `~> 2.5` and plurimath-parslet `~> 3.0`.
- `etassia batch` discovers every registered notation's extensions, continues
  after individual file failures, and exits 1 when any input failed.
- #62 renamed most of the gem's parser, renderer, layout and diagram-model
  classes. Every rename below is a plain name change: nothing was removed
  except where a row says so.

- Diagram model classes (`Etassia::Diagram`):

  | Old name | New name |
  | --- | --- |
  | `Diagram::GanttChart` | `Diagram::Gantt` |
  | `Diagram::QuadrantChart` | `Diagram::Quadrant` |
  | `Diagram::RadarChart` | `Diagram::Radar` |
  | `Diagram::ArchitectureDiagram` | `Diagram::Architecture` |
  | `Diagram::ArchitectureDiagram::Group` | `Diagram::Architecture::Group` |
  | `Diagram::ArchitectureDiagram::Service` | `Diagram::Architecture::Service` |
  | `Diagram::ArchitectureDiagram::Edge` | `Diagram::Architecture::Edge` |
  | `Diagram::SankeyDiagram` | `Diagram::Sankey` |
  | `Diagram::PacketDiagram` | `Diagram::Packet` |
  | `Diagram::TreemapDiagram` | `Diagram::Treemap` |
  | `Diagram::XYChart` | `Diagram::XyChart` |
  | `Diagram::BlockDiagram` | `Diagram::Block` |
  | `Diagram::Block` (single block) | `Diagram::BlockNode` |
  | `Diagram::RequirementDiagram` | `Diagram::Requirement` |
  | `Diagram::Requirement` (single requirement) | `Diagram::RequirementNode` |

  The last two pairs each reuse a name: the old per-item class moves aside so
  the whole-diagram class can take its plain name.

- Parser classes (`Etassia::Parser`): every class ending in `Parser` dropped
  that suffix, e.g. `Parser::FlowchartParser` -> `Parser::Flowchart`. Applies
  to `Block`, `C4`, `ClassDiagram`, `ErDiagram`, `Error`, `Flowchart`,
  `Gantt`, `GitGraph`, `Info`, `Kanban`, `Mindmap`, `Packet`, `Pie`,
  `Quadrant`, `Radar`, `Requirement`, `Sankey`, `Sequence`, `StateDiagram`,
  `Timeline`, `Treemap`, `UserJourney`. `Parser::XYChartParser` became
  `Parser::XyChart` (suffix dropped and capitalization changed).
  `Parser::Architecture` already had a plain name and did not change.
  `Parser::Grammars::XYChart` became `Parser::Grammars::XyChart`
  (capitalization only; every other grammar class kept its name).

- Renderer classes (`Etassia::Renderer`): every class ending in `Renderer`
  dropped that suffix, e.g. `Renderer::FlowchartRenderer` ->
  `Renderer::Flowchart`. Applies to `Architecture`, `Block`, `C4`,
  `ClassDiagram`, `ErDiagram`, `Error`, `Flowchart`, `Gantt`, `Info`, `Pie`,
  `Quadrant`, `Requirement`, `Sankey`, `Sequence`, `StateDiagram`,
  `Timeline`, `UserJourney`. `Renderer::XYChart` became `Renderer::XyChart`
  (capitalization only).

- The `Etassia::Transform` module was renamed to `Etassia::Layout`, and every
  class ending in `Transform` dropped that suffix at the same time, e.g.
  `Transform::FlowchartTransform` -> `Layout::Flowchart`. Applies to
  `Architecture`, `Block`, `C4`, `ClassDiagram`, `ErDiagram`, `Error`,
  `Flowchart`, `Gantt`, `Info`, `Pie`, `Quadrant`, `Requirement`, `Sankey`,
  `Sequence`, `StateDiagram`, `Timeline`, `UserJourney`. Classes that already
  had a plain name only moved namespace: `Transform::GitGraph`,
  `Transform::Kanban`, `Transform::Mindmap`, `Transform::Packet`,
  `Transform::Radar`, `Transform::Treemap`, `Transform::Base` became
  `Layout::GitGraph`, `Layout::Kanban`, `Layout::Mindmap`, `Layout::Packet`,
  `Layout::Radar`, `Layout::Treemap`, `Layout::Base`.
  `Transform::XYChart` became `Layout::XyChart` (namespace and
  capitalization). `Transform::TransformError` was removed; its replacement
  is `Etassia::Layout::LayoutError`.

- The `Etassia::Parser::Transforms` module was renamed to
  `Etassia::Parser::Builders`; class names inside it did not change, e.g.
  `Parser::Transforms::Flowchart` -> `Parser::Builders::Flowchart`,
  `Parser::Transforms::Kanban::BoardBuilder` ->
  `Parser::Builders::Kanban::BoardBuilder`. `Parser::Transforms::XYChart`
  became `Parser::Builders::XyChart` (capitalization only, on top of the
  namespace rename).

### Fixed

- Render every Mermaid case recorded as valid by the pinned oracle in the
  committed compatibility corpus.
- Emit well-formed UTF-8 SVG for every committed rendered conformance case,
  including escaped text and non-UTF-8 process locales.
- Report invalid input, unknown CLI values, and source-triggered stack or heap
  exhaustion through Etassia's error and exit-status contracts instead of
  leaking raw VM failures or failing silently.
- Honor theme typography, paint and palette roles across the supported
  Mermaid diagrams, including partial custom themes completed from defaults.

## [0.1.0]

Initial tagged version (`v0.1.0`), released before this changelog existed.
