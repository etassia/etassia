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

## Hardening follow-ups

Resource-limit APIs, structured diagnostics and additional fuzz targets are
tracked in the issue tracker. Trusted publishing is used for RubyGems; PyPI
provenance is tracked separately.
