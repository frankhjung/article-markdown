---
status: completed
---

# REQ-006 Adopt an Explicit R Markdown Transform Pipeline

The R Markdown renderer in [make.R](../files/make.R) previously relied on
regex-based HTML rewrites and ran `validate_image_sources()` *before*
`normalize_rmd_html()`. As a result, `<header id="title-block-header">`
wrapping and `header-attrs.js` removal remained unvalidated, `<pre><code>`
blocks were vulnerable to regex rewrites, and failures left raw un-normalised
`public/article.html` outputs behind on disk. See [GLOSSARY.md](GLOSSARY.md)
for canonical domain terminology.

## Decision

Formalise R Markdown HTML rendering in [make.R](../files/make.R) as an ordered
Transform Pipeline backed by `xml2` DOM transforms, a temporary staging
directory, and a concise Validation Gate scoped to R Markdown-specific
invariants. Publish-time HTML security validation (external `<script src>`,
non-HTTPS, `data:`, `file:`, and unmanaged `<img>` schemes) remains owned
solely by [payload.sh](../scripts/blogger/payload.sh) to avoid duplicating
policy across R and Bash.

### Module Layout, Runtime Dependencies, and Propagation

- **Single sourceable entrypoint:** Keep all pipeline stages inside a single
  self-contained [make.R](../files/make.R) with a guarded CLI entrypoint
  (`sys.nframe() == 0L`). Defer loading `rmarkdown` to the render stage so pure
  DOM transform and Validation Gate functions can be sourced and tested offline
  with base R and `xml2` alone.
- **Adopt `xml2` DOM manipulation:** Parse and normalise rendered HTML via
  `xml2` (supported locally and via `libxml2-dev` in
  `ghcr.io/frankhjung/gnur:4.6.2`, superseding
  [REQ-002](REQ-002-externalising-rmarkdown-graphs.md)'s pure-base-R HTML
  post-processing note). Fail cleanly if `xml2` is unavailable.
- **Hard-link propagation scope:** Hard-link updated [make.R](../files/make.R)
  into `cheltenham-climate/make.R` and `test-rmd/make.R` only. Leave legacy
  `.Rmd` folders (`lean4-proof/` and `magnetic-monopoles/`) untouched (boundary
  policy tracked in [REQ-008](REQ-008-publisher-hardening-backlog.md)).

### Ordered Transform Pipeline and Temporary Staging

Execute HTML compilation through an upfront configuration check followed by five
ordered stages:

1. **Configuration validation:** Validate `IMAGE_BASE_URL` when non-empty (must
   start with `https://` and include a host, with no whitespace, `?`, `#`, `.`,
   or `..` segments) and derive `img_prefix` (`images/` when unset;
   `<IMAGE_BASE_URL>/images/` when set).
2. **Stage 1 — Render (Effectful Stage):** Render `.Rmd` with controlled
   `rmarkdown::html_document` options (`css = NULL`, `theme = NULL`,
   `highlight = NULL`, `self_contained = FALSE`, inlined
   [article.css](../files/article.css) header, `mathjax_config()`, and
   `format$intermediates_generator <- NULL`) into a temporary sibling staging
   directory inside `out_dir` (`tempfile("rmd-stage-", tmpdir = out_dir)` with
   `intermediates_dir` set to the staging directory and guaranteed `on.exit()`
   cleanup).
3. **Stage 2 — Stage Images (Effectful Stage):** Collect regular files from
   `images/` and `<stage_dir>/<files_dir_name>/figure-html/`, abort on filename
   collisions between static and generated images, and copy both sets into
   `<stage_dir>/images/`.
4. **Stage 3 — DOM Transforms (Pure Stage):** Parse the staged HTML once with
   `xml2::read_html()` and apply in-memory DOM transforms:
   - Remove `<script>` elements referencing `header-attrs.js`.
   - Wrap leading `h1`–`h6` `.title`, `.subtitle`, `.author`, and `.date`
     headings in `<header id="title-block-header">` when absent.
   - Rewrite managed `<img src>` attributes (`images/<file>` and
     `<files_dir_name>/figure-html/<file>`) to `<img_prefix><file>` without
     touching `<pre><code>` blocks, scheme-qualified URLs, or `..` paths.
5. **Stage 4 — Validation Gate (Pure Stage):** Run R Markdown-specific invariant
   checks once on the final `xml2` DOM and staged image file list.
6. **Stage 5 — Commit (Effectful Stage):** Only after Stage 4 succeeds,
   serialise the validated `xml2` DOM to a temporary HTML file inside `out_dir`,
   replace `<out_dir>/images/` from `<stage_dir>/images/`, and move the
   temporary HTML file into `output_file` (`public/article.html`). Any failure
   in Stages 1–4 cleans up `<stage_dir>` and leaves existing
   `public/article.html` and `public/images/` untouched.

### Validation Gate Invariants

The Validation Gate fails closed on R Markdown-specific invariants:

- **Header and metadata:** Exactly one `<body>` containing exactly one
  `<header id="title-block-header">`; zero `<script>` tags referencing
  `header-attrs.js`.
- **Image sources and staged files:** Every `<img>` outside `<pre>` must carry
  a non-empty `src` with no unrewritten local or `knitr` paths (no leading `/`,
  `..`, `<files_dir_name>/`, or `article_files/`), and every managed asset
  (`<img_prefix><filename>`) must be a single path segment present as a regular
  file in staged `images/`.
- **Configuration:** Reject malformed or non-HTTPS `IMAGE_BASE_URL` values
  before rendering starts.

Downstream publish-time HTML security rules (HTTPS-only external `<script src>`
and allowlisted `<img>` URL schemes) are enforced in a single place by
[payload.sh](../scripts/blogger/payload.sh).

### Verification and CI Integration

- **Offline unit tests:** Maintain concise deterministic offline tests in
  [test-rmd-pipeline.R](../scripts/tests/test-rmd-pipeline.R) using base R
  assertions and `xml2` (zero `testthat` or `rmarkdown` dependency). Source
  [make.R](../files/make.R) directly to verify `IMAGE_BASE_URL` validation, DOM
  transforms, R Markdown Validation Gate checks, image filename collisions,
  offline `xml2`-to-payload extraction, and the `move_rendered_file()` PDF
  commit helper (`test_move_rendered_file()`).
- **Publisher round-trip compatibility:** Verify via
  [test-rmd-payload.sh](../scripts/tests/test-rmd-payload.sh) that full rendered
  and `xml2`-serialised HTML round-trips cleanly through
  [payload.sh](../scripts/blogger/payload.sh)
  (`blogger_payload_extract_post_payload` and
  `blogger_payload_validate_post_payload`), preserving inline MathJax loader
  scripts and rewritten HTTPS image URLs while stripping
  `<header id="title-block-header">`.
- **Makefile targets:** Split [Makefile](../Makefile) test targets into
  `test-shell`, `test-python`, `test-rmd-pipeline`, and `test-rmd-roundtrip`,
  keeping `test-rmd` available as an article build target. `make test` runs the
  lightweight offline suites (`test-shell`, `test-python`, and
  `test-rmd-pipeline`) locally (base R plus `xml2` for R tests), while
  `make check` also runs `lintr` on [make.R](../files/make.R) and
  [test-rmd-pipeline.R](../scripts/tests/test-rmd-pipeline.R) when installed.
  `test-rmd-roundtrip` is intentionally excluded from `make test` (`SHELL_TESTS`
  filters out [test-rmd-payload.sh](../scripts/tests/test-rmd-payload.sh))
  because it runs a full end-to-end render of `test-rmd/article.Rmd` requiring
  `rmarkdown`, `knitr`, `ggplot2`, `pandoc`, and `xml2`; it runs on demand
  locally and in the containerised `rmd-pipeline` CI job.
- **Continuous integration:** Update [ci.yml](../.github/workflows/ci.yml) so
  the `ubuntu-latest` `scripts` job invokes `make test-shell` and
  `make test-python`, and add an `rmd-pipeline` job using
  `docker://ghcr.io/frankhjung/gnur:4.6.2` (triggered on `config/**`,
  `scripts/**`, `files/make.R`, `test-rmd/**`, `.github/workflows/**`, and
  `Makefile`) to run `make test-rmd-pipeline`, `lintr`, and
  `make test-rmd-roundtrip`.

### Explicit Non-Goals

- Modifying PDF rendering (`pdf_document`) in [make.R](../files/make.R)
  *(later superseded by the local PDF rendering follow-up below)*.
- Changing Markdown builds ([article_md.mk](../files/article_md.mk) or
  `build_md`).
- Altering CLI arguments (`make.R <source.Rmd> <output.(html|pdf)>`), the
  `IMAGE_BASE_URL` environment contract,
  [article_rmd.mk](../files/article_rmd.mk), or
  [publish.yml](../.github/workflows/publish.yml) invocations.
- Duplicating [payload.sh](../scripts/blogger/payload.sh)'s publish-time HTML
  security checks inside [make.R](../files/make.R).
- Re-linking legacy `.Rmd` folders (`lean4-proof/` and `magnetic-monopoles/`).
- Pruning unreferenced static files from `images/` during image staging.

## Consequences

- Eliminates regex fragility on rendered HTML via `xml2` DOM parsing while
  keeping [make.R](../files/make.R) and
  [test-rmd-pipeline.R](../scripts/tests/test-rmd-pipeline.R) compact after an
  architectural simplification that removed duplicated publish-time security
  checks and backup/rollback choreography for ephemeral `public/` outputs.
- Guarantees `public/` outputs are updated only when all R Markdown invariants
  pass, while keeping single ownership of publish-time HTML validation in
  [payload.sh](../scripts/blogger/payload.sh).
- Enables fast offline unit testing and full containerised regression coverage
  across the R Markdown to [payload.sh](../scripts/blogger/payload.sh) boundary.
- Establishes `xml2` as an explicit runtime requirement alongside `rmarkdown` in
  `ghcr.io/frankhjung/gnur:4.6.2`.

## Follow-up Update: Local PDF Rendering

- **Local-only PDF scope:** HTML (`public/article.html`) remains the default
  local target and the sole format built in
  [publish.yml](../.github/workflows/publish.yml). PDF rendering
  (`make <slug> output=pdf` or `cd <slug> && make pdf`) is strictly local-only
  and is excluded from GitHub Actions workflows.
- **Root cause fixed:** Passing `output_file = "public/<slug>.pdf"` directly
  to `rmarkdown::render()` caused Pandoc and `pdflatex` to run inside
  `public/`, breaking relative `images/banner.jpg` paths, while the default
  `fig_crop = "auto"` emitted missing `magick` warnings on generated plots.
- **Implementation in [make.R](../files/make.R):**
  - `render_pdf(source_file, output_file)` compiles using
    `rmarkdown::pdf_document` (`toc = TRUE`, `toc_depth = 3`,
    `fig_crop = FALSE`, `includes` set to `files/preamble.tex`) into a
    temporary PDF filename inside `dirname(source_file)` (omitting
    `output_dir`) with `on.exit()` cleanup, so `knitr`, Pandoc, and `pdflatex`
    resolve `images/*` and `files/preamble.tex` relative to the article
    directory.
  - `move_rendered_file(source_path, dest_path)` moves the finished PDF to
    `output_file` (`public/<slug>.pdf`), creating parent directories, treating
    identical source and destination paths as a no-op, overwriting existing
    outputs, and falling back to `file.copy()` plus `unlink()` across
    filesystems.
  - Hard-linked via `make update-links` into active R Markdown folders
    (`cheltenham-climate/make.R` and `test-rmd/make.R`).
- **Verification:** `move_rendered_file()` is covered offline by
  `test_move_rendered_file()` in
  [test-rmd-pipeline.R](../scripts/tests/test-rmd-pipeline.R) (zero
  `rmarkdown` dependency), alongside verified local PDF builds on
  `cheltenham-climate` and `test-rmd`, `make check`, and `make test`.
