# Security policy

Etassia renders diagram source to static SVG without a browser engine, JVM
or JavaScript evaluation. The intended safety properties are:

- Rendering is pure parsing, layout and SVG emission; no shell commands,
  network calls, or JavaScript execution occur in the Ruby or Rust paths.
- PlantUML `!include` resolution is confined to the source directory and
  explicit include paths; it is not a general filesystem reader.
- Grammar artifacts are compiled ahead of time and checksummed.
- Output is static SVG Tiny 1.2; click callbacks are never executed and
  only href anchor links are emitted.
- Frontmatter/directive processing bounds nesting, alias expansion and
  numeric literal lengths.
- Parser and render fuzz harnesses run in the `fuzz-corpus` workflow.

## Reporting

Please report suspected vulnerabilities privately through GitHub's security
advisory flow for the affected repository (`etassia/etassia`,
`etassia/etassia-rs`, or the relevant binding repository). Do not open a
public issue with exploit details.

Include the affected version or commit, source input, runtime/binding,
observed behavior and expected behavior. Maintainers will acknowledge the
report and coordinate a fix and disclosure through the repository advisory.

## Threat model

The untrusted input is the diagram source (including frontmatter, init
directives, PlantUML includes and DIM documents). The renderer must remain a
pure function of that input and the version triple:

- **No code execution**: Mermaid `%%{...}%%` directives, PlantUML `!python`
  and `!{...}` preprocessor expressions, and `!include` directives are
  handled without evaluating user code; unsupported preprocessors are refused
  with a clear diagnostic.
- **No network or subprocess I/O**: the Ruby and Rust renderers do not invoke
  Graphviz, PlantUML, Mermaid CLI, shells or HTTP clients.
- **Bounded resources**: frontmatter YAML loading bounds nesting (256),
  alias walks (512), value counts (10,000) and numeric literal length (1,000);
  `Engine` converts stack and allocation exhaustion into a `PipelineError`;
  parser/emitter limits and structured diagnostics are tracked in etassia#549
  and etassia-rs#92.
- **Static output**: SVG is emitted directly as XML; click callbacks are
  never executed and only href anchors are written. PlantUML link rewriting
  escapes attribute and label text.

## Supply chain

- Grammar artifacts are compiled ahead of time and checksummed.
- Release workflows use OIDC trusted publishing (RubyGems and PyPI) with no
  long-lived registry tokens; platform wheels vendor the engine built from
  the pinned etassia-rs commit.
- Fuzz coverage: scheduled differential (Ruby vs mermaid-js) and native parity
  (Rust vs Ruby) harnesses run in `.github/workflows/fuzz.yml`; the C ABI and
  wasm parsers are exercised by the deterministic corpus parity suites.

## CVE response

Report privately via GitHub security advisories. Maintainers triage within
five business days, publish a patched release via the repository release
workflows, and coordinate disclosure and credit through the advisory.
