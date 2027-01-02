# Versioning and releases

Etassia is pre-1.0. This file is the contract behind each version number.

## What 0.x promises

Version `0.MINOR.PATCH`:

- **PATCH** releases fix bugs and do not change the public API below.
- **MINOR** releases may change the public API. Every such change is listed
  under `### Changed` or `### Removed` in [CHANGELOG.md](CHANGELOG.md), with
  the old and new behaviour.
- **1.0.0** is not scheduled. Until then nothing outside the public API is
  stable.

Rendered SVG is not byte-stable across any release. Diagram output improves as
the corpus pass rate rises; do not diff it.

## Public API

Only these are covered by the promise:

| Surface | Contract |
|---|---|
| `Etassia.render(source, options = {})` | Returns an SVG String; raises on unparseable or unsupported input. |
| `Etassia::Engine#render(source, options = {})` | Same behaviour; documented `options` include `theme:` (name, `Theme` or Hash), `verbose:`, `today:`, and `layout_engine:` (`:grid` or `:elk`). Unknown keys are ignored; invalid documented values may raise. |
| CLI `etassia render`, `etassia batch`, `etassia types`, `etassia version` (`--version`, `-V`) | Command names, documented options, `render` exiting 1 on error. `batch` continues after per-file failures and exits 1 when one or more files fail. |
| `Etassia::VERSION` | The released version string. |

## Internal

Everything else, whatever its visibility, may change in any release without a
changelog entry: parsers, grammars, diagram models, transforms, renderers,
`Etassia::Svg`, layout, `DiagramRegistry`, `Theme::Registry`, error class
hierarchy, and the notation plugin shapes that item 10 introduces. A notation
plugin shape becomes public only when this file lists it.

## Releasing

1. Merge changes; each releasable one adds a bullet under `## [Unreleased]`.
2. Open a Release PR: rename `[Unreleased]` to `[X.Y.Z] - YYYY-MM-DD`, add an
   empty `[Unreleased]`, and set `lib/etassia/version.rb` to `X.Y.Z`. It
   merges through the same required checks as any other PR. No spec pin needs
   updating: `spec/etassia_spec.rb` derives the version from `version.rb`.
3. The maintainer dispatches the `release` workflow (`workflow_dispatch`). It
   ships the version in `lib/etassia/version.rb`: repository-owned steps
   verify the checked `main` head, build the source gem and the five
   precompiled platform gems (bundling `libetassia_ffi`), push the tag
   `vX.Y.Z` and publish with RubyGems Trusted Publishing. The workflow never
   writes to `main` and never bumps a version.
4. The changelog preflight (`scripts/check_changelog.rb <next_version>`) must
   pass before the publishing job starts. It is a prerequisite job in
   `release.yml`, so a missing or empty release section stops the workflow
   before any publishing logic runs.

## The release never writes to `main`

`main` is protected, and the shipped version arrives on it through the
Release PR of step 2, reviewed and checked like any other change. The
workflow's only write is the tag, so there is no branch-protection bypass to
grant.

- The release job uses the GitHub checks API to assert that the workflow
  source is the current `main` head and that this exact SHA has successful
  `fast-lane` and `full-lane` checks
  (`scripts/check_release_source.rb checked-main`). A failing assertion aborts
  before the build.
- The tag push is idempotent: `vX.Y.Z` is created only when the remote does
  not have it, whatever commit an existing tag points at.
- The publish is idempotent too: a gem version RubyGems already holds counts
  as done, so a dispatch repeated after a failed run resumes where the
  earlier one stopped.
- Tag pushes made with `GITHUB_TOKEN` trigger no workflows; nothing downstream
  relies on them running.

## Release entrypoint

`release.yml` accepts only `workflow_dispatch`, initiated by a maintainer.
The former `repository_dispatch` (`do-release`) entrypoint was removed
because it could reach delegated publishing logic without the local changelog
preflight. CI still sends the independent `tests-passed` notification after
its fast lane; tag pushes do not start a release.

The tracked workflow contains the complete publishing implementation. It does
not call a reusable workflow or install a release helper: its only external
workflow actions are checkout and Ruby setup, both pinned to immutable commit
SHAs. Its `next_version` input is an optional assertion and nothing more:
`skip` (the default) publishes `lib/etassia/version.rb` as it stands, `x.y.z`
requires version.rb to hold that version, and `major`, `minor` and `patch`
are refused because the workflow does not bump.

## Open

- Both pre-item-12 cuts: blocked on items 01 and 10/16 landing.
