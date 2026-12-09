---
status: accepted
---

# REQ-003 Direct Blogger Publishing Without Docker

## Background and Problem Statement

The `publish` job in [publish.yml](../.github/workflows/publish.yml) currently
invokes `docker://ghcr.io/frankhjung/blogger:1.4` to downscale embedded base64
images inside `article.html` and publish posts to Google Blogger.

Relying on an external container image adds container pull latency, hides OAuth
and Blogger API retry/error logic outside this repository, and exists primarily
because Markdown builds ([article_md.mk](../files/article_md.mk)) run Pandoc
with `--embed-resources`, which base64-inlines images (+33% size overhead).

Existing Markdown article images in this repository routinely approach or
breach Blogger's ~1 MB practical HTML ceiling when base64-encoded:

- `ai-impact-on-professions/images/banner.jpg` (`842 KB` raw → `~1.12 MB`
  base64)
- `alien-intelligence/images/*` (`925 KB` combined raw → `~1.23 MB` base64)
- `linux-desktop/images/banner.jpg` (`1.3 MB` raw → `~1.73 MB` base64)
- `the-big-questions/images/podcast.png` (`7.6 MB` raw → `~10.1 MB` base64)

## Platform Constraints (Google Blogger API v3)

- **Direct HTML publishing (`posts.insert` / `posts.update`):** Supported
  natively over HTTPS JSON endpoints
  (`https://www.googleapis.com/blogger/v3/blogs/{blogId}/posts`) using an
  OAuth 2.0 Bearer access token exchanged at
  `https://oauth2.googleapis.com/token` from the existing four GitHub secrets
  (`BLOGGER_BLOG_ID`, `BLOGGER_CLIENT_ID`, `BLOGGER_CLIENT_SECRET`,
  `BLOGGER_REFRESH_TOKEN`; see [refresh_token.md](refresh_token.md)).
- **No direct image upload endpoint:** Blogger REST API v3 does not support
  multipart or binary media uploads. Images referenced in a post must either be
  hosted externally at public HTTPS `<img src="...">` URLs or embedded as
  `data:image/...` URIs within the ~1 MB HTML body limit.

## Settled Architectural Decisions

1. **Docker boundary:** Replace only `docker://ghcr.io/frankhjung/blogger:1.4`.
   Keep `frankhjung/pandoc:3.1.11.1` (`build_md`) and
   `ghcr.io/frankhjung/gnur:4.5.2` (`build_rmd`) unchanged for reproducible
   document rendering.
2. **Unified external image hosting (`blog-assets`):** Externalise Markdown
   images to `public/images/` and host them on the orphan `blog-assets` branch
   via `raw.githubusercontent.com`, matching the R Markdown pipeline from
   [REQ-002](REQ-002-externalising-rmarkdown-graphs.md). Local builds without
   `IMAGE_BASE_URL` keep relative `images/<file>` paths for offline viewing.
   Authors manage image dimensions and EXIF metadata explicitly via
   `make image-resize` and `make image-annotate`.
3. **Post identity and idempotency (drafts only):** Live posts are never
   re-published; corrections are posted as blog comments. The publisher looks
   up posts by exact case-sensitive `title`
   (`status=draft&status=live`, `view=ADMIN`):
   - no match → create post via `posts.insert`
   - exactly one draft match → update that draft via `posts.update`
   - any live match → abort ("already published; post a comment instead")
   - more than one draft match → abort to prevent ambiguous overwrites
4. **Draft-first publication state:** Add boolean `workflow_dispatch` input
   `draft` defaulting to `true`. Runs create or update a draft by default.
   Because Blogger REST API v3 ignores `isDraft` inside the JSON body and
   defaults `posts.insert` to live, the publisher must pass `?isDraft=true` or
   `?isDraft=false` explicitly as a URL query parameter on `posts.insert`.
   Setting `draft=false` inserts a new post live (`?isDraft=false`), or updates
   a matched draft via `posts.update` and publishes it via `posts.publish`.
5. **HTML payload normalisation:** Keep local `public/article.html` as a
   standalone HTML5 document. Before posting to Blogger, extract inline
   `<style>` blocks, external head `<script src="https://...">` tags, and inner
   `<body>` content, stripping the rendered title header so Blogger renders
   `title` once without nested `<html>`/`<head>`/`<body>` tags.
6. **Metadata ownership and YAML parsing:** Derive default `title` and `labels`
   from the article's YAML front matter (`title:` and `tags:` in `article.md`
   or `article.Rmd`) using `python3` (`yaml.safe_load`, pre-installed locally
   and on `ubuntu-latest`) so 80-column-wrapped flow arrays, YAML block lists,
   and colons in titles parse reliably. Keep `article_title` and
   `article_labels` on `workflow_dispatch` as optional overrides; `article_name`
   is the sole required dispatch input when running a build. Front matter `tags`
   are used verbatim as Blogger labels, and R Markdown templates
   ([files/article.Rmd](../files/article.Rmd),
   [test-rmd/article.Rmd](../test-rmd/article.Rmd)) are normalised to YAML list
   `tags: [...]`.
7. **Publisher runtime:** Implement the Blogger publisher as a Bash script
   (`scripts/publish-blogger.sh`) using `curl` and `jq` (`set -euo pipefail`,
   ShellCheck-clean), supporting exponential backoff on HTTP `429`/`5xx`,
   secret-safe error logging, `--preflight` validation before asset mutation,
   and `--dry-run` for local offline verification.
8. **Template propagation:** Re-link updated
   [article_md.mk](../files/article_md.mk) and `files/image-url.lua` across all
   10 existing `.md` subfolders for consistency, even though published articles
   are not rebuilt. Leave legacy `.Rmd` folders (`lean4-proof`,
   `magnetic-monopoles`) untouched per
   [REQ-002](REQ-002-externalising-rmarkdown-graphs.md).
9. **Non-destructive blog-assets archiving (`make archive`):**
   `make archive name=<article>` fetches `origin/blog-assets` and, when
   `<article>/` exists on `origin/blog-assets`, creates and pushes an annotated
   tag `archive/<article>-assets` pointing to `origin/blog-assets` without
   deleting `<article>/` from `blog-assets` (so live Blogger image URLs under
   `raw.githubusercontent.com` never return 404). When `<article>/` does not
   exist on `origin/blog-assets`, log a notice and skip creating
   `archive/<article>-assets`.
10. **Scoped article CSS and unified code styling:** Blogger injects post
    content into its own page, so global selectors (`:root`, `html`, `body`,
    `h1`, `a`, `img`) would restyle the whole blog. Suppress Pandoc's built-in
    stylesheet via `-M document-css=false` (metadata boolean, as `-V` passes a
    truthy string) and disable Pandoc syntax highlighting (`--no-highlight` on
    Pandoc < 3.8 / `--syntax-highlighting=none` on Pandoc >= 3.8, matching
    [make.R](../files/make.R) `highlight = NULL`) so Pandoc never emits unscoped
    `html` or `.sourceCode` rules. Move `:root` custom properties onto
    `.article-md`, scope all screen and `@media print` selectors in
    [article.css](../files/article.css) under `.article-md`, and wrap rendered
    bodies in `<div class="article-md">...</div>` at build time.
11. **Head scripts preserved safely:** Copy complete multi-line external
    `<script ... src="https://...">...</script>` elements from `<head>` (such as
    Pandoc's two-line MathJax tag in R Markdown builds) into the Blogger
    payload so maths renders. Inline head scripts are dropped, and any head
    `<script src>` not starting with `https://` aborts pre-flight validation.
12. **Image size limits:** Fail the build if any staged `public/images/*` file
    exceeds 1 MB or 1600 px wide. Authors fix offenders with
    `make image-resize` before publishing.
13. **Image URL rewriting for Markdown:** Use a Pandoc Lua filter
    (`files/image-url.lua`) that rewrites relative `images/<file>` and
    `./images/<file>` sources to `${IMAGE_BASE_URL}/images/<file>` when
    `IMAGE_BASE_URL` is set. This runs inside the existing `pandoc` container
    with no extra tools.

### Explicit Non-Goals

- Removing `frankhjung/pandoc:3.1.11.1` or `ghcr.io/frankhjung/gnur:4.5.2` from
  build jobs.
- Runtime image resizing or re-encoding inside the Blogger publisher script.
- Rewriting or migrating legacy `.Rmd` folders (`lean4-proof`,
  `magnetic-monopoles`).
- Supporting platforms other than Google Blogger REST API v3.
- Re-publishing or updating live posts. Corrections to published articles are
  made as blog comments.
- Retitling posts via the pipeline. Rename a draft in the Blogger UI, or
  delete the stale draft and re-run.
- Resizing images in already published articles, or making legacy `.Rmd`
  articles pass the new payload invariants.

## State and Fail-Fast Invariants

- **Pre-flight HTML invariants:** Abort before mutating `blog-assets` or writing
  to Blogger if extracted HTML contains `data:image/` URIs, is empty after
  stripping wrappers, lacks the `<div class="article-md">` wrapper, contains an
  unscoped `:root`, `body`, or `html` selector, contains a `<script src>` not
  starting with `https://`, or exceeds `1,000,000` bytes. In live/`--preflight`
  runs, every `<img src>` must start with `https://`; in `--dry-run` mode,
  relative `images/<file>` paths are also permitted so offline local builds can
  be verified.
- **Title header stripping:** Strip both Pandoc's
  `<header id="title-block-header">` and `rmarkdown`'s `<div id="header">`
  so Blogger renders the title once for `.md` and `.Rmd` articles. Confirm exact
  `rmarkdown` header markup with a `test-rmd` container build during
  implementation.
- **Image size invariant:** Every staged image must be at most 1 MB and
  1600 px wide. `the-big-questions/images/podcast.png` (7.9 MB, 2816 px) and
  `linux-desktop/images/banner.jpg` (1.3 MB) breach this, but both articles
  are already published and are not rebuilt.
- **Live post invariant:** The publisher never calls `posts.update`,
  `posts.publish`, or `posts.revert` on a post that is already live.
- **Pre-flight and asset ordering invariant:** In `publish`, run
  `scripts/publish-blogger.sh --preflight` (validating HTML invariants,
  exchanging OAuth credentials, and confirming no live post or duplicate draft
  blocks publication) **before** pushing `images/*` to `origin/blog-assets`
  under the `publish-blog-assets` concurrency group, and then invoke
  `scripts/publish-blogger.sh` to create/update the Blogger post once
  `blog-assets` is pushed.
- **Credential safety:** Never print `BLOGGER_CLIENT_SECRET`,
  `BLOGGER_REFRESH_TOKEN`, or exchanged `access_token` values in logs or curl
  error traces (`--silent --show-error`, never `set -x` around token steps).
- **Retry and failure behaviour:** Treat HTTP `400`, `401`, `403`, and `404` as
  non-retryable terminal errors with concise diagnostic messages. Retry HTTP
  `429` and `5xx` responses up to 3 times with exponential backoff.
- **Archive safety invariant:** Before running `git rm -r` on `main`,
  `make archive` must verify that `archive/<name>` (and
  `archive/<name>-assets` when `<name>/` exists on `origin/blog-assets`) does
  not already exist locally or on `origin`, and must never delete `<name>/`
  from `origin/blog-assets`.

## Proposed Architecture

```mermaid
flowchart LR
    MD["article.md + images/*"] --> MDMake["article_md.mk (pandoc)"]
    Rmd["article.Rmd + images/*"] --> MakeR["make.R (gnur)"]
    MDMake --> HTML["public/article.html (scoped CSS)"]
    MakeR --> HTML
    MDMake --> Imgs["public/images/* (<=1MB, <=1600px)"]
    MakeR --> Imgs
    HTML --> Artifact["GitHub Actions Artefact"]
    Imgs --> Artifact
    Artifact --> Preflight["publish-blogger.sh --preflight"]
    Preflight --> PushAssets["Push images to blog-assets"]
    PushAssets --> Script["publish-blogger.sh"]
    Script --> Blogger["Blogger REST API v3"]
```

## Proposed Changes

### Markdown Build Template ([files/article_md.mk](../files/article_md.mk))

- Replace `--embed-resources` and `--css files/article.css` with an inline
  `<style>` header injection for scoped `files/article.css`
  (`--include-in-header`), add `-M document-css=false`, and disable Pandoc
  syntax highlighting (`--syntax-highlighting=none` if supported, else
  `--no-highlight`).
- Wrap the body in `<div class="article-md">` via `--include-before-body` and
  `--include-after-body`.
- Stage `images/*` into `public/images/` alongside `public/article.html`.
- Add `--lua-filter files/image-url.lua` to rewrite relative `images/<file>`
  and `./images/<file>` sources to `${IMAGE_BASE_URL}/images/<file>` when
  `IMAGE_BASE_URL` is set.

### Shared Files ([files/](../files/) and `test-rmd/`)

- Add `files/image-url.lua` and hard-link it into each `.md` article's `files/`
  folder alongside `article.css`.
- Move `:root` custom properties onto `.article-md` and scope all screen and
  `@media print` selectors in [article.css](../files/article.css) under
  `.article-md`.
- Update [make.R](../files/make.R) to add the `.article-md` wrapper via
  `includes(before_body, after_body)` for `test-rmd`.
- Normalise YAML front matter in [files/article.Rmd](../files/article.Rmd)
  (`tags: [example]`) and [test-rmd/article.Rmd](../test-rmd/article.Rmd)
  (`tags: [test]`).
- Re-link `files/article_md.mk` and `files/image-url.lua` across all 10
  existing `.md` article folders.

### Native Blogger Publisher (`scripts/publish-blogger.sh`)

- Accept CLI flags: `--source-file`, `--title`, `--labels`, `--blog-id`,
  `--client-id`, `--client-secret`, `--refresh-token`, `--draft`,
  `--preflight`, and `--dry-run`.
- Extract `<style>` blocks, complete multi-line external head
  `<script ... src="https://...">...</script>` elements, and inner `<body>`
  content (excluding the title header), validate payload invariants, and emit
  JSON via `jq`.
- Exchange `refresh_token` for `access_token` at
  `https://oauth2.googleapis.com/token`.
- List draft and live posts for the blog (`status=draft&status=live`,
  `view=ADMIN`, paginating `nextPageToken` as needed) and match exact `title`.
  In `--preflight` mode, exit `0` when `0` matches or `1` draft match is found
  (aborting on live or `>1` draft matches) without writing to Blogger. In
  publish mode, execute `posts.insert?isDraft=true|false`, or `posts.update`
  plus optional `posts.publish` on a matched draft.

### GitHub Actions Workflow ([publish.yml](../.github/workflows/publish.yml))

- **Inputs:** Keep `article_name` (required when running a build), optional
  `article_title` and `article_labels` string inputs, and boolean `draft`
  (default: `true`).
- **`validate` job:** Skip the build when all string inputs are empty; fail if
  `article_title` or `article_labels` is supplied without `article_name`.
  Ignore `draft` in these checks, because a boolean input always has a value.
- **`detect` job:** Parse YAML front matter via `python3` (`yaml.safe_load`) to
  extract fallback `title` and `tags` when `article_title` or `article_labels`
  is omitted, and export resolved metadata as job outputs.
- **`build_md` job:** Pass `IMAGE_BASE_URL` into the `pandoc` step and upload
  both `public/article.html` and `public/images/*` in the `article` artefact.
- **`build_md` and `build_rmd` jobs:** After the container step, run an image
  size check on the runner host (ImageMagick `identify`, pre-installed on
  `ubuntu-latest`) and fail before artefact upload if any staged image exceeds
  1 MB or 1600 px wide.
- **`publish` job:** Check out `scripts/publish-blogger.sh`, run
  `scripts/publish-blogger.sh --preflight` before pushing `images/*` to
  `origin/blog-assets`, and then run `scripts/publish-blogger.sh` directly on
  `ubuntu-latest` to create or update the Blogger post.

### Root Makefile ([Makefile](../Makefile))

- Update `new-article` so newly scaffolded `.md` articles also hard-link
  `files/image-url.lua` into `$(name)/files/image-url.lua`.
- Update `update-links` so all `.md` folders link `files/article_md.mk` and
  `files/image-url.lua` without overwriting legacy `.Rmd` folders
  (`lean4-proof`, `magnetic-monopoles`).
- Update `archive` to fetch `origin/blog-assets` (when the remote branch
  exists), run pre-flight tag-collision checks before modifying `main`, tag
  `origin/blog-assets` as `archive/$(name)-assets` and push
  `archive/$(name)-assets` when `$(name)/` is present on `origin/blog-assets`,
  and skip with an informational notice when absent.

### Documentation ([README.md](../README.md))

- Update the Pipeline Overview diagram, Build/Publishing documentation, and
  Docker Images section to remove `ghcr.io/frankhjung/blogger:1.4`, document
  unified `blog-assets` hosting and image size limits (`<= 1 MB`, `<= 1600 px`)
  for `.md` and `.Rmd`, and document optional dispatch overrides plus the
  `draft` default.
- Update the Archiving Articles section to document the
  `archive/<article>-assets` tag and optional standalone assets tarball export:

  ```bash
  git archive --format=tar.gz -o "./archives/${article}-assets.tar.gz" \
    "archive/${article}-assets" "$article"
  ```

## Verification Plan

### Automated Checks

1. **Shell linting, YAML parsing, and formatting:**
   - Run `shellcheck scripts/publish-blogger.sh` with zero warnings.
   - Verify the YAML front-matter parser extracts `title` and `tags` cleanly
     across single-line arrays (`ai-impact-on-professions`), 80-column-wrapped
     arrays (`alien-intelligence`), block lists (`why-lean`), and normalised
     `test-rmd`.
   - Validate Markdown line wrapping (80 columns) across modified docs.
2. **Markdown build, scaffolding, and image rewrite verification:**
   - Scaffold a temporary `.md` article with `new-article` (or inspect links)
     to confirm `files/image-url.lua` is linked and builds succeed.
   - Build `test-md` and `ai-impact-on-professions` locally without
     `IMAGE_BASE_URL` and confirm scoped `<style>` is inlined with zero
     unscoped `:root`/`html`/`body` rules, `public/images/*` is populated, and
     `src="images/..."` remains relative.
   - Rebuild with `IMAGE_BASE_URL` set and confirm all `<img>` tags rewrite to
     `${IMAGE_BASE_URL}/images/...` with zero `data:image/` URIs.
3. **Publisher dry-run, pre-flight, and fail-fast checks:**
   - Run `scripts/publish-blogger.sh --dry-run` against rendered `article.html`
     and inspect generated JSON payload (`title`, `labels`, `.article-md`
     wrapper, extracted `content` without `<html>`, `<body>`, or title header).
   - Confirm multi-line MathJax `<script ... src="https://...">...</script>` is
     preserved intact for `test-rmd`, while local `<script src="/...">` aborts.
   - Simulate `--preflight` against mocked responses returning a live match and
     two draft matches, confirming exit before any `blog-assets` push or write
     call.
   - Simulate an oversized payload (`> 1 MB`), unrewritten local `<img>` in
     non-dry-run mode, and missing secret to confirm fail-fast exits.
   - Confirm the image size check fails on `podcast.png` (2816 px, 7.9 MB).
4. **Archive target verification:**
   - Test `make archive` against a temporary local bare remote (both with and
     without `<article>/` on `blog-assets`, and with a pre-existing tag
     collision) to verify `archive/<name>-assets` is created and pushed,
     `git rm -r` is blocked on tag collision, and `<article>/images/*` remains
     intact at the tip of `blog-assets`.

### Manual Verification

1. Trigger `publish article` via `workflow_dispatch` on `test-md` supplying
   only `article_name=test-md` (`draft=true`), verify `--preflight` passes,
   `blog-assets` receives `test-md/images/*`, and the draft post renders
   cleanly in Blogger without restyling the surrounding blog theme.
2. Re-run `publish article` on `test-md` with the same title and verify the
   existing draft post updates in place without creating a duplicate post.
3. Re-run with `draft=false` and verify the draft is published live.
4. Re-run once more and verify `--preflight` aborts before pushing
   `blog-assets` because a live post with that title exists. Delete the test
   post from Blogger afterwards.
