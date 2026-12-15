---
status: completed
---

# REQ-007 Simplify Publish Orchestration and Runtime Policy

The workflow in [publish.yml](../.github/workflows/publish.yml) previously mixed
input validation, ~70 lines of inline Python metadata resolution, article-type
branching, ~30 lines of inline `blog-assets` Git choreography, and duplicated
container tags across workflows without offline unit coverage. See
[GLOSSARY.md](GLOSSARY.md) for canonical domain terminology.

## Decision

Separate workflow orchestration into pure planning, an immutable Build Artefact
contract, a thin effectful Asset Branch script, and one authoritative Runtime
Policy verified fail-closed in CI.

### Pure Build Plan and Runtime Policy

- **Authoritative Runtime Policy:** Declare active container images (`pandoc`
  and `gnur`) once in [runtimes.json](../config/runtimes.json).
- **Pure planning module:** Move input validation, dual-manuscript detection,
  front-matter parsing, title/label resolution, and version parity checks into
  [publish_plan.py](../scripts/publish_plan.py).
  - Empty dispatch inputs yield a `SkipPlan` (`build: false`).
  - Overrides without `article_name`, missing manuscripts, or folders with both
    `article.md` and `article.Rmd` fail closed.
  - `check-versions` parses all `.github/workflows/*.yml` files against
    [runtimes.json](../config/runtimes.json) and fails on drifted tags,
    unmanaged container images, or unused policy entries.

### Immutable Build Artefact Contract

- Build jobs (`build_md` and `build_rmd`) build HTML only (`make -B <slug>`,
  producing `article.html`, never PDF) and run `write-manifest` to bundle
  `manifest.json` (`slug`, `article_type`, `title`, `labels`, `has_images`)
  alongside `article.html` and optional `images/*`.
- The `publish` job runs `verify-manifest` before any remote mutation, checking
  manifest schema, expected slug, non-empty `article.html`, and strict
  `has_images` consistency with `images/`.
- Downstream preflight, Asset Branch publishing, and Draft Post writes consume
  verified manifest outputs exclusively rather than ad-hoc cross-job flags.

### Effectful Asset Branch Publisher

- Extract inline Git choreography from
  [publish.yml](../.github/workflows/publish.yml) into
  [publish-assets.sh](../scripts/publish-assets.sh).
- Enforce lowercase kebab-case slugs (excluding `-assets`), reject missing or
  empty `--images-dir`, fail closed on unreachable remotes without creating
  orphan branches, replace `<slug>/images/` only when changed, and push without
  `--force`.

### Verification and Non-Goals

- Offline Python unit and CLI tests in
  [test_publish_plan.py](../scripts/tests/test_publish_plan.py) (`make
  test-python`), Shell integration tests in
  [test-publish-assets.sh](../scripts/tests/test-publish-assets.sh) (`make
  test-shell`), and `ruff` + `check-versions` in `make check` and
  [ci.yml](../.github/workflows/ci.yml).
- **Explicit non-goals:** Building or exposing PDF output in GitHub Actions
  workflows ([publish.yml](../.github/workflows/publish.yml) and
  [ci.yml](../.github/workflows/ci.yml)) — PDF rendering remains local-only —
  replacing static `uses: docker://` workflow steps with dynamic `docker run`,
  scanning historical completed REQs for older container tags, Blogger
  publisher client hardening (tracked in
  [REQ-008](REQ-008-publisher-hardening-backlog.md)), and Makefile hard-link
  exclusions (tracked in [REQ-009](REQ-009-article-template-link-boundary.md)).

## Consequences

- Concentrates workflow planning, manifest verification, and version drift
  checks in one pure, offline-tested Python module.
- Isolates Asset Branch Git side effects behind a ShellCheck-clean,
  integration-tested shell boundary.
- Keeps workflow YAML declarative while preventing silent container tag drift.

## Completion Note

Implemented [runtimes.json](../config/runtimes.json),
[publish_plan.py](../scripts/publish_plan.py),
[publish-assets.sh](../scripts/publish-assets.sh), offline test suites under
`scripts/tests/`, and updated [publish.yml](../.github/workflows/publish.yml),
[ci.yml](../.github/workflows/ci.yml), and [Makefile](../Makefile). Verified
with `make check` and `make test`.
