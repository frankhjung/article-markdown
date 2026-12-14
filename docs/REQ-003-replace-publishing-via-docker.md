---
status: completed
---

# REQ-003 Direct Blogger Publishing Without Docker

## Background and Problem Statement

The `publish` job in [publish.yml](../.github/workflows/publish.yml) currently
invokes `docker://ghcr.io/frankhjung/blogger:1.4` to downscale embedded base64
images inside `article.html` and publish posts to Google Blogger.

Relying on an external container image adds container pull latency and hides
OAuth and Blogger API retry and error logic outside this repository. Under
[REQ-002](REQ-002-externalising-rmarkdown-graphs.md), R Markdown builds already
externalise images to the `blog-assets` Asset Branch, whereas Markdown builds
([article_md.mk](../files/article_md.mk)) retain Pandoc `--embed-resources`
(embedded base64 images) and Blogger supplies its own theme CSS. See
[GLOSSARY.md](GLOSSARY.md) for canonical domain terminology.

Removing `ghcr.io/frankhjung/blogger:1.4` means embedded `.md` images are no
longer downscaled at publish time. Authors compress `.md` images locally via a
hardened `make image-resize` target (followed by EXIF copyright attribution via
`make image-annotate`), while the native publisher enforces Blogger's ~1 MB Post
Payload ceiling before any upload or Asset Branch mutation.

## Platform Constraints (Google Blogger API v3)

- **Direct HTML publishing (`posts.insert` / `posts.patch`):** Supported
  natively over HTTPS JSON endpoints
  (`https://www.googleapis.com/blogger/v3/blogs/{blogId}/posts`) using an
  OAuth 2.0 Bearer access token exchanged at
  `https://oauth2.googleapis.com/token` from the existing four GitHub secrets
  (`BLOGGER_BLOG_ID`, `BLOGGER_CLIENT_ID`, `BLOGGER_CLIENT_SECRET`,
  `BLOGGER_REFRESH_TOKEN`; see [refresh_token.md](refresh_token.md)).
- **No direct image upload endpoint:** Blogger REST API v3 does not support
  multipart or binary media uploads. Images referenced in a Post must either be
  hosted externally at public HTTPS `<img src="...">` URLs (`.Rmd` builds) or
  embedded as `data:image/...` URIs within the ~1 MB Post Payload limit (`.md`
  builds).

## Settled Architectural Decisions

1. **Docker boundary:** Replace only `docker://ghcr.io/frankhjung/blogger:1.4`.
   Keep `frankhjung/pandoc:3.1.11.1` (`build_md`) and
   `ghcr.io/frankhjung/gnur:4.5.2` (`build_rmd`) unchanged for reproducible
   document rendering.
2. **Image strategy (`.Rmd` external, `.md` embedded with hardened resize):**
   Keep [REQ-002](REQ-002-externalising-rmarkdown-graphs.md)'s `blog-assets`
   external hosting for `.Rmd` Articles only. Keep Pandoc `--embed-resources`
   unchanged in [article_md.mk](../files/article_md.mk) and `build_md` (no
   `image-url.lua` filter or `.md` folder re-linking). Harden `image-resize` in
   [Makefile](../Makefile) to run
   `magick "$$input" -resize '1600x>' -strip -quality 82 "$$output"` (executed
   *before* `make image-annotate`) so 1600 px coloured-pencil banners compress
   to ~150–300 KB raw (~200–400 KB base64) and stay well under 1 MB.
3. **Unified `<header id="title-block-header">` delimiter and Post Payload
   extraction:** Keep local `public/article.html` as a standalone Compiled
   Article styled by [article.css](../files/article.css) for offline preview,
   with no CSS scoping or `.article-md` wrapper changes. Because Pandoc `.md`
   builds already wrap title metadata in standalone
   `<header id="title-block-header">...</header>` lines while `rmarkdown`
   (`theme = NULL`) emits bare `.title`, `.subtitle`, `.author`, and `.date`
   headings plus a dangling `<script src="...header-attrs.js"></script>` in
   `<head>`, update [make.R](../files/make.R) (hard-linked to
   `cheltenham-climate/make.R` and `test-rmd/make.R` only) to strip
   `header-attrs.js` and wrap `rmarkdown`'s leading title/subtitle/author/date
   headings in `<header id="title-block-header">...</header>`. In
   `scripts/publish-blogger.sh`, use pure Bash/`awk`/`sed` (no `python3`
   dependency in the publisher script) to extract complete external
   `<script ... src="https://...">...</script>` elements from `<head>` plus
   inner `<body>` content (preserving `rmarkdown`'s inline MathJax loader in
   `<body>`) minus `<header id="title-block-header">...</header>`, dropping
   `<style>` blocks and non-HTTPS or inline `<head>` scripts.
4. **Draft-only publication and Post identity:** Strictly draft-only (no `draft`
   workflow input, no `posts.publish`; review and publish manually in the
   Blogger UI). Scan all pages across
   `status=draft&status=live&status=scheduled` (`fetchBodies=false`,
   `maxResults=500`) for exact case-sensitive `title` matches:
   - 0 matches → create Draft Post via `POST .../posts?isDraft=true`
   - 1 `DRAFT` match (and 0 `LIVE`/`SCHEDULED` matches) → update Draft Post in
     place via `PATCH .../posts/{postId}`
   - any `LIVE` or `SCHEDULED` match → abort without writing
   - more than 1 `DRAFT` match → abort without writing
   Assert `.status == "DRAFT"` on every `2xx` write response.
5. **Post Payload size ceiling (`<= 1 MB`):** Abort in
   `scripts/publish-blogger.sh` before any network write or `blog-assets`
   mutation if the extracted Post Payload exceeds `1,000,000` bytes.
6. **Metadata ownership, YAML parsing, and deterministic label sync:** Derive
   default `title` and Blogger `labels` from YAML front matter (`title:` and
   `tags:` in `article.md` or `article.Rmd`) via `python3` (`yaml.safe_load`,
   pre-installed on `ubuntu-latest`) in `publish.yml`'s `detect` job so
   80-column-wrapped flow arrays, YAML block lists, and colons in titles parse
   reliably. Fail fast in `detect` if the resolved `title` is empty or if any
   tag contains a comma (`,`). Keep `article_title` and `article_labels` on
   `workflow_dispatch` as optional overrides; `article_name` is the sole
   required dispatch input when running a build. Always emit an explicit
   `"labels": [...]` array (including `"labels": []` when empty) on both `POST`
   and `PATCH` so removed tags are cleared from existing Draft Posts. Normalise
   [files/article.Rmd](../files/article.Rmd) (`tags: [example]`) and
   [test-rmd/article.Rmd](../test-rmd/article.Rmd) (`tags: [test]`) to YAML
   sequences.
7. **Publisher runtime, credentials, and idempotent retries
   (`scripts/publish-blogger.sh`):** Adapt
   `test-publish/scripts/publish_blogger.sh` as a ShellCheck-clean Bash script
   (`set -Eeuo pipefail`, `shopt -s inherit_errexit`, `awk`, `sed`, `curl`,
   `jq`, cleanup trap, and `--api-base-url` / `--token-url` test overrides).
   Pass credentials in CI exclusively via `BLOGGER_BLOG_ID`,
   `BLOGGER_CLIENT_ID`, `BLOGGER_CLIENT_SECRET`, and `BLOGGER_REFRESH_TOKEN`
   environment variables (falling back locally to `BLOG_ID`, `CLIENT_ID`,
   `CLIENT_SECRET`, and `REFRESH_TOKEN`), avoiding secret CLI flags in
   `publish.yml` so credentials never appear in process `argv`. Retry HTTP `429`
   and `5xx` responses up to 3 times with exponential backoff; when a
   non-idempotent `POST .../posts?isDraft=true` fails with HTTP `5xx`, re-run
   the full-page title scan before retrying and switch to `PATCH` if the Draft
   Post was already created.
8. **Slug reservation and non-destructive `blog-assets` archiving:** Permanently
   reserve archived Article slugs so historical `blog-assets` URLs cannot be
   overwritten:
   - `make new-article`: abort if `<name>/` exists locally or if tag
     `archive/<name>` or `archive/<name>-assets` exists locally or on `origin`.
   - `publish.yml` (`publish` job): abort before mutating `blog-assets` if tag
     `archive/<article_name>` or `archive/<article_name>-assets` exists on
     `origin`.
   - `make archive name=<article>`: require `HEAD` to be on `main` with a clean
     working tree and index, fetch `origin/blog-assets` and remote `archive/*`
     tags, verify zero tag collisions locally or on `origin` before running
     `git tag` or `git rm -r`, and when `<article>/` exists on
     `origin/blog-assets`, create and push annotated tag
     `archive/<article>-assets` pointing to `origin/blog-assets` without
     deleting `<article>/` from `blog-assets` (logging a notice and skipping the
     assets tag when absent).

## Explicit Non-Goals

- Externalising images in `.md` builds ([article_md.mk](../files/article_md.mk),
  `build_md`, `image-url.lua`, or re-linking existing `.md` subfolders).
- Scoping [article.css](../files/article.css) or adding `.article-md` wrappers.
- Publishing Posts live or modifying `LIVE` or `SCHEDULED` Posts via the API.
- Runtime image resizing or re-encoding inside CI or
  `scripts/publish-blogger.sh`.
- Introducing a `python3` runtime dependency inside
  `scripts/publish-blogger.sh`.
- Removing `frankhjung/pandoc:3.1.11.1` or `ghcr.io/frankhjung/gnur:4.5.2` from
  build jobs.
- Supporting platforms other than Google Blogger REST API v3, or retitling Posts
  via the pipeline (rename a Draft Post in the Blogger UI, or delete the stale
  Draft Post and re-run; never reuse an `<article>` folder for a new Post once
  its Post is `LIVE`).
- Rewriting or migrating legacy `.Rmd` folders (`lean4-proof`,
  `magnetic-monopoles`).

## State and Fail-Fast Invariants

- **Pre-flight Post Payload invariants:** Abort before mutating `blog-assets` or
  writing to Blogger if the extracted Post Payload is empty after stripping
  wrappers, exceeds `1,000,000` bytes, contains any `<script src>` not starting
  with `https://`, or (in live/`--preflight` runs) contains an `<img src>` that
  is neither `https://...` nor `data:image/...`. In `--dry-run` mode, relative
  `images/<file>` paths are also permitted so offline local `.Rmd` builds can be
  verified.
- **Unified title header invariant:** Both `.md` (Pandoc default) and `.Rmd`
  ([make.R](../files/make.R) normalisation) Compiled Articles wrap leading
  title, subtitle, author, and date metadata in standalone
  `<header id="title-block-header">...</header>` lines, and `.Rmd` Compiled
  Articles contain no dangling `header-attrs.js` `<script>` tag.
- **Draft-only, full-scan, and status post-condition invariant:** Never call
  `PATCH` or `posts.publish` on `LIVE` or `SCHEDULED` Posts, scan all pages
  across `draft`, `live`, and `scheduled` before deciding so duplicate drafts or
  live/scheduled collisions cannot be masked by pagination, and verify
  `.status == "DRAFT"` on every `2xx` write response.
- **Pre-flight, archived-slug, and asset ordering invariant:** In `publish`,
  under the `publish-blog-assets` concurrency group, verify neither
  `archive/<article_name>` nor `archive/<article_name>-assets` exists on
  `origin` and run `scripts/publish-blogger.sh --preflight` (validating Post
  Payload invariants, exchanging OAuth credentials, and confirming no
  `LIVE`/`SCHEDULED` Post or duplicate `DRAFT` blocks publication) **before**
  pushing `.Rmd` `images/*` to `origin/blog-assets`, and then invoke
  `scripts/publish-blogger.sh` to create or update the Draft Post.
- **Credential safety:** Pass secrets via environment variables in CI (never via
  CLI flags in `publish.yml`), and never print `BLOGGER_CLIENT_SECRET`,
  `CLIENT_SECRET`, `BLOGGER_REFRESH_TOKEN`, `REFRESH_TOKEN`, or exchanged
  `access_token` values in logs or `curl` error traces (`-sS`, never `set -x`
  around token steps).
- **Retry and idempotency behaviour:** Treat HTTP `400`, `401`, `403`, and `404`
  as non-retryable terminal errors with concise diagnostic messages. Retry HTTP
  `429` and `5xx` responses up to 3 times with exponential backoff; on HTTP
  `5xx` from `POST .../posts?isDraft=true`, re-scan posts by title before
  retrying and switch to `PATCH .../posts/{postId}` if the Draft Post landed.
- **Archive and slug-reservation safety invariant:** `make new-article` and
  `publish.yml` must reject slugs matching existing `archive/<name>` or
  `archive/<name>-assets` tags. Before creating tags or running `git rm -r`,
  `make archive` must verify `HEAD` is on `main`, the working tree and index are
  clean, and `archive/<name>` (plus `archive/<name>-assets` when `<name>/`
  exists on `origin/blog-assets`) does not already exist locally or on `origin`,
  and must never delete `<name>/` from `origin/blog-assets`.

## Proposed Architecture

```mermaid
flowchart LR
    MD["article.md + images/*"] --> MDMake["article_md.mk (pandoc, embedded images)"]
    Rmd["article.Rmd + images/*"] --> MakeR["make.R (gnur, external images + title-block-header)"]
    MDMake --> HTML["public/article.html"]
    MakeR --> HTML
    MakeR --> Imgs["public/images/*"]
    HTML --> Artifact["GitHub Actions Artefact"]
    Imgs -.-> Artifact
    Artifact --> SlugCheck["Verify slug not archived + publish-blogger.sh --preflight"]
    SlugCheck --> PushAssets["Push .Rmd images to blog-assets (if present)"]
    PushAssets --> Script["publish-blogger.sh (draft-only POST/PATCH)"]
    Script --> Blogger["Blogger REST API v3"]
```

## Proposed Changes

Note that `.md` build templates ([article_md.mk](../files/article_md.mk),
`build_md`) and [article.css](../files/article.css) remain unchanged, and
existing `.md` and legacy `.Rmd` (`lean4-proof`, `magnetic-monopoles`)
subfolders are not re-linked.

### Shared R Markdown Build Script and Templates

- Update [files/make.R](../files/make.R) (and hard-link to
  `cheltenham-climate/make.R` and `test-rmd/make.R` only):
  - Remove the dangling `<script src="...header-attrs.js"></script>` tag left
    behind when `<output>_files/` is deleted.
  - Wrap `rmarkdown`'s bare top-of-`<body>` `.title`, optional `.subtitle`,
    `.author`, and `.date` headings in standalone
    `<header id="title-block-header">` and `</header>` lines matching Pandoc's
    HTML5 output.
- Normalise YAML front matter in [files/article.Rmd](../files/article.Rmd)
  (`tags: [example]`) and [test-rmd/article.Rmd](../test-rmd/article.Rmd)
  (`tags: [test]`) so `yaml.safe_load` extracts lists consistently.

### Native Blogger Publisher (`scripts/publish-blogger.sh`)

- Adapt `test-publish/scripts/publish_blogger.sh` into
  `scripts/publish-blogger.sh` using pure Bash (`set -Eeuo pipefail`,
  `shopt -s inherit_errexit`, cleanup trap), `awk`, `sed`, `curl`, and `jq`
  (zero `python3` dependency).
- Accept CLI flags: `--source-file`, `--title`, `--labels`, `--blog-id`,
  `--client-id`, `--client-secret`, `--refresh-token`, `--api-base-url`,
  `--token-url`, `--preflight`, and `--dry-run` (no `--draft` flag, as
  publishing is strictly draft-only), defaulting credentials from
  `BLOGGER_BLOG_ID` (`BLOG_ID`), `BLOGGER_CLIENT_ID` (`CLIENT_ID`),
  `BLOGGER_CLIENT_SECRET` (`CLIENT_SECRET`), and `BLOGGER_REFRESH_TOKEN`
  (`REFRESH_TOKEN`).
- Extract the Post Payload with `awk`/`sed`: keep complete external
  `<script ... src="https://...">...</script>` elements from `<head>` and inner
  `<body>` content (including `rmarkdown`'s inline MathJax loader in `<body>`)
  while stripping `<header id="title-block-header">...</header>`, `<style>`
  blocks, and inline or non-HTTPS `<head>` scripts.
- Validate pre-flight Post Payload invariants (non-empty content,
  `<= 1,000,000` bytes, `https://`-only `<script src>`, and valid `<img src>`
  schemes) before making any network or repository mutation.
- Emit JSON via `jq` (`--rawfile` to avoid `ARG_MAX` limits), always sending an
  explicit `"labels": [...]` array (`[]` when `--labels` is empty or omitted),
  and support `--dry-run` for offline payload inspection.
- Exchange `refresh_token` for `access_token` at `--token-url` (default
  `https://oauth2.googleapis.com/token`).
- Scan all pages of `status=draft&status=live&status=scheduled`
  (`fetchBodies=false`, `maxResults=500`) for exact `title` matches:
  - In `--preflight` mode, exit `0` only when 0 matches or 1 `DRAFT` match is
    found; abort on any `LIVE`/`SCHEDULED` match or `> 1` `DRAFT` match without
    writing to Blogger.
  - In publish mode, execute `POST .../posts?isDraft=true` for 0 matches, or
    `PATCH .../posts/{postId}` for 1 `DRAFT` match, with up to 3 exponential
    backoff retries on HTTP `429`/`5xx`, re-scanning by title before retrying a
    `5xx` `POST` (switching to `PATCH` if the Draft Post was created), and
    asserting `.status == "DRAFT"` on the returned JSON response.

### GitHub Actions Workflow ([publish.yml](../.github/workflows/publish.yml))

- **Inputs:** Keep `article_name` (sole required input when running a build) and
  make `article_title` and `article_labels` optional override strings.
- **`validate` job:** Skip the build when all inputs are empty; fail if
  `article_title` or `article_labels` is supplied without `article_name`.
- **`detect` job:** Parse YAML front matter via `python3` (`yaml.safe_load`) to
  extract fallback `title` and `tags` when `article_title` or `article_labels`
  is omitted, fail fast if the resolved `title` is empty or any tag contains a
  comma (`,`), and export resolved metadata as job outputs.
- **`build_md` and `build_rmd` jobs:** Keep `build_md` (embedded base64 images)
  and `build_rmd` (`IMAGE_BASE_URL` + `public/images/*` upload) unchanged.
- **`publish` job:** Check out `scripts/publish-blogger.sh`, verify via
  `git ls-remote --tags origin` that neither `archive/${article_name}` nor
  `archive/${article_name}-assets` exists, run
  `scripts/publish-blogger.sh --preflight` (receiving `BLOGGER_*` secrets via
  `env:`) before pushing `.Rmd` `images/*` to `origin/blog-assets`, and then run
  `scripts/publish-blogger.sh` directly on `ubuntu-latest` to create or update
  the Draft Post.

### Root Makefile ([Makefile](../Makefile))

- **`image-resize`:** Update ImageMagick invocation to
  `magick "$$input" -resize '1600x>' -strip -quality 82 "$$output"` so `.md`
  banners compress cleanly within the 1 MB embedded HTML budget before running
  `make image-annotate`.
- **`new-article`:** Check both local directory existence and existing
  `archive/$(name)` / `archive/$(name)-assets` tags (locally and on `origin`
  when reachable) before creating `<name>/`.
- **`archive`:** Verify `HEAD` is on `main` and `git status --porcelain` is
  clean, fetch `origin/blog-assets` (when the remote branch exists) and remote
  `archive/$(name)*` tags, run pre-flight tag-collision checks before running
  `git tag` or `git rm -r`, create and push annotated tag
  `archive/$(name)-assets` pointing to `origin/blog-assets` when `$(name)/` is
  present on `origin/blog-assets`, and skip with an informational notice when
  absent. Leave `update-links` unchanged.

### Documentation ([README.md](../README.md))

- Update the Pipeline Overview diagram, Build and Publishing documentation, and
  Docker Images section to remove `ghcr.io/frankhjung/blogger:1.4`, document
  draft-only publishing, `.md` embedded vs `.Rmd` `blog-assets` image handling,
  the 1 MB Post Payload ceiling, and optional dispatch overrides.
- Fix the Blog Images section to document running `make image-resize` followed
  by `make image-annotate` in sequence.
- Update the Archiving Articles section to document slug reservation, the
  `archive/<article>-assets` tag, and optional standalone assets tarball export:

  ```bash
  git archive --format=tar.gz -o "./archives/${article}-assets.tar.gz" \
    "archive/${article}-assets" "$article"
  ```

## Verification Plan

### Automated Checks

1. **Shell, R, YAML, and Markdown linting:**
   - Run `shellcheck scripts/publish-blogger.sh` with zero warnings.
   - Run `Rscript -e "print(lintr::lint('files/make.R'))"` with zero warnings.
   - Verify the `detect` YAML front-matter parser extracts `title` and `tags`
     cleanly across single-line arrays (`ai-impact-on-professions`),
     80-column-wrapped arrays (`alien-intelligence`), block lists (`why-lean`),
     and normalised `files/article.Rmd` / `test-rmd/article.Rmd`, and aborts on
     missing `title` or comma-containing tags.
   - Validate Markdown line wrapping (80 columns) across modified docs.
2. **Image compression, HTML delimiter normalisation, and `--dry-run` checks:**
   - Test `make image-resize` followed by `make image-annotate` on a sample
     banner PNG, verifying `<= 1600` px dimensions, stripped generator bloat,
     preserved copyright EXIF tags, and `< 400` KB JPEG output.
   - Build `test-md`, `test-rmd`, and `cheltenham-climate` locally, verifying
     `make.R` strips `header-attrs.js` and wraps `.Rmd` title/author/date
     headings in `<header id="title-block-header">...</header>`.
   - Run `scripts/publish-blogger.sh --dry-run` against both `.md` and `.Rmd`
     `public/article.html` outputs to confirm `<style>` blocks and
     `<header id="title-block-header">...</header>` are stripped, external
     HTTPS `<head>` scripts and `rmarkdown`'s inline `<body>` MathJax loader are
     preserved, `"labels": [...]` emits `[]` when `--labels` is empty, `test-md`
     retains `data:image/...` URIs, and `test-rmd` permits relative
     `images/<file>` paths under `--dry-run`.
3. **Pre-flight, fail-fast, and `POST` `5xx` idempotency checks (mocked API):**
   - Simulate `--preflight` against mocked responses returning a `LIVE` match, a
     `SCHEDULED` match, and two `DRAFT` matches across paginated results,
     confirming early abort before any `blog-assets` push or write call.
   - Simulate an oversized Post Payload (`> 1,000,000` bytes), a non-HTTPS
     `<script src>` in the Post Payload, a relative `images/<file>` `<img src>`
     in live/`--preflight` mode, a write response returning `status != "DRAFT"`,
     and missing `BLOGGER_*` / fallback credentials to confirm fail-fast exits.
   - Simulate HTTP `429`/`5xx` responses to confirm 3 exponential backoff
     retries, including a `POST` returning HTTP `503` after creating the draft
     to confirm re-scan failover to `PATCH` without creating duplicate drafts,
     and HTTP `400`/`401`/`403`/`404` to confirm immediate non-retryable
     failure.
4. **Slug reservation and archive target verification:**
   - Test `make new-article` and `make archive` against a temporary local bare
     remote (with and without `<article>/` on `blog-assets`, on a non-`main`
     branch, with a dirty working tree, and with a pre-existing `archive/<name>`
     tag) to verify archived slugs are blocked, dirty or non-`main` trees abort
     before creating tags, `archive/<name>-assets` is created and pushed when
     assets exist, and `<article>/images/*` remains intact on `blog-assets`.

### Manual Verification

1. Trigger `publish article` via `workflow_dispatch` on `test-md` supplying only
   `article_name=test-md`, verify `--preflight` passes without touching
   `blog-assets`, and verify the Draft Post renders cleanly in Blogger using
   Blogger's own CSS.
2. Trigger `publish article` via `workflow_dispatch` on `test-rmd` supplying
   only `article_name=test-rmd`, verify `--preflight` passes, `blog-assets`
   receives `test-rmd/images/*`, and the Draft Post renders external images and
   MathJax cleanly without duplicate title headers.
3. Re-run `publish article` on `test-md` with the same title (and with an
   `article_labels` override, then empty) and verify the existing Draft Post
   updates in place and synchronises labels cleanly without creating a duplicate
   Post.
4. Publish the `test-md` Draft Post manually in the Blogger UI, re-run
   `publish article` once more, and verify `--preflight` aborts because a `LIVE`
   Post with that title exists. Delete the test Posts from Blogger afterwards.
