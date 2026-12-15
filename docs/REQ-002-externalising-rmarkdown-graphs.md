---
status: completed
---

# REQ-002 Externalising R Markdown Graphs for Blogger Publishing

## Goal Description

`cheltenham-climate/public/article.html` currently compiles to **2.10 MB
(`2,095,631` bytes)** because [make.R](../files/make.R) sets
`self_contained = TRUE`, which base64-encodes every image inline:

| Component                            |     Raw Size | Base64 Size in HTML |      Share |
| :----------------------------------- | -----------: | ------------------: | ---------: |
| `images/banner.jpg` (1600×779 JPEG)  |       954 KB |            1,272 KB |      60.7% |
| 6 `ggplot2` PNG charts               |       596 KB |              794 KB |      37.9% |
| HTML markup + embedded `article.css` |        30 KB |               30 KB |       1.4% |
| **Total `public/article.html`**      | **1,580 KB** |        **2,096 KB** | **100.0%** |

Google Blogger imposes a ~1 MB practical ceiling on post HTML bodies, and the
Blogger REST API v3 (`posts.insert` / `posts.update`, used by
`ghcr.io/frankhjung/blogger:1.4`) accepts only an HTML body—it has **no image
upload endpoint**.

This requirement switches R Markdown HTML builds from inline base64 data URIs to
separate image files in `public/images/` (shrinking `public/article.html` from
**2.10 MB to ~30 KB**, a **98.6% reduction**), keeps `files/article.css`
inlined inside `<style>` tags, and updates
[publish.yml](../.github/workflows/publish.yml) to publish those separate image
files to a persistent HTTPS URL before posting `article.html` to Blogspot.

> **Note:** [REQ-003](REQ-003-replace-publishing-via-docker.md) supersedes the
> `ghcr.io/frankhjung/blogger:1.4` container step and `publish` job ordering in
> this document with native draft-only Blogger publishing
> (`scripts/publish-blogger.sh`), adding archived-slug and `--preflight` checks
> before mutating `blog-assets` and normalising `.Rmd` `<header>` delimiters in
> [make.R](../files/make.R). [REQ-006](REQ-006-rmd-transform-pipeline.md)
> subsequently supersedes the pure-base-R regex HTML post-processing note with
> an `xml2` Transform Pipeline and single fail-closed Validation Gate. See
> [GLOSSARY.md](GLOSSARY.md) for canonical domain terminology.

## Decisions and Non-Goals

### Settled Architectural Decisions

1. **Image hosting target:** Publish `<article>/public/images/*` to a dedicated
   orphan `blog-assets` branch in `frankhjung/article-markdown` (public
   repository) and serve images via `raw.githubusercontent.com`:
   `https://raw.githubusercontent.com/frankhjung/article-markdown/blog-assets/<article>/images/<file>`.
   Because generated plots live in gitignored `public/` and `make archive`
   deletes `<article>/` from `main` after tagging, `blog-assets` keeps `main`
   clean and survives archiving without external cloud buckets.
2. **Scope (R Markdown only):** Apply external image rendering only to R
   Markdown builds ([make.R](../files/make.R),
   [article_rmd.mk](../files/article_rmd.mk),
   [files/article.Rmd](../files/article.Rmd),
   [cheltenham-climate/article.Rmd](../cheltenham-climate/article.Rmd),
   [test-rmd/article.Rmd](../test-rmd/article.Rmd),
   [publish.yml](../.github/workflows/publish.yml), and
   [README.md](../README.md)).
3. **Asset lifecycle and concurrency:** Each `publish` run replaces
   `<article>/images/` cleanly on `blog-assets` (`rm -rf` that article's
   `images/` folder before copying new files, preserving other articles'
   assets), runs under a `concurrency` group (`publish-blog-assets`,
   `cancel-in-progress: false`) to prevent `git push` races, and pushes assets
   **before** calling the Blogger publisher so OAuth retries are idempotent
   (superseded in [REQ-003](REQ-003-replace-publishing-via-docker.md) by
   archived-slug and `--preflight` gates prior to pushing `blog-assets`).
4. **Fail-fast build invariants:** [make.R](../files/make.R) must abort
   (`stop()`) on any filename collision between `images/` and generated plots,
   any `<img src="...">` retaining a leading `/`, `<output>_files/`, or
   `article_files/`, or any referenced image missing from `public/images/`.
5. **Selective template propagation:** Hard-link updated
   [make.R](../files/make.R) and [article_rmd.mk](../files/article_rmd.mk)
   into `cheltenham-climate/` and `test-rmd/` only.
6. **Plot resolution:** Set `dev = "png"` and `dpi = 150` (1200 px wide at
   `fig.width = 8`) in `knitr::opts_chunk$set(...)` so charts stay crisp on
   HiDPI displays while keeping `blog-assets` PNGs compact.

### Explicit Non-Goals

- Externalising images in Markdown builds
  ([article_md.mk](../files/article_md.mk) `--embed-resources` and `build_md`).
- Running `make update-links` across older `.Rmd` folders (`lean4-proof`,
  `magnetic-monopoles`, `overlap-layout-consensus`).
- Changing `make pdf` relative image path resolution in
  [make.R](../files/make.R) *(later superseded in
  [REQ-006](REQ-006-rmd-transform-pipeline.md#follow-up-update-local-pdf-rendering),
  where `render_pdf()` renders in the article directory before moving the PDF
  to `public/`)*.

### Docker Image Assessment (`ghcr.io/frankhjung/gnur:4.5.2`)

**No changes or rebuilds are required** for
`docker://ghcr.io/frankhjung/gnur:4.5.2`:

1. **External figure rendering:** `self_contained = FALSE` and `fig.path` are
   built into `rmarkdown` and `knitr`, using the same base `grDevices::png`
   device the container already uses prior to base64 encoding.
2. **HTML post-processing & CSS inlining:** Staging `public/images/*`, inlining
   [article.css](../files/article.css), rewriting `<img src="...">` paths, and
   enforcing invariants use **pure base R** (`readLines`, `writeLines`, `gsub`,
   `file.copy`, `Sys.getenv`)—zero new R packages (`xml2`, `stringr`, `svglite`)
   or system binaries (`magick`, `optipng`) are needed.
3. **Environment propagation:** GitHub Actions forwards step `env:` variables
   (`IMAGE_BASE_URL`) into `docker://` steps automatically, and verified local
   testing confirms `R --quiet --slave --vanilla` inherits process environment
   variables via `Sys.getenv("IMAGE_BASE_URL")`.
4. **R 4.5.2 language compatibility:**
   [cheltenham-climate/article.Rmd](../cheltenham-climate/article.Rmd) relies
   only on base R (`|>` pipe, R ≥ 4.1), `knitr`, and `ggplot2` (`linewidth`,
   `ggplot2` ≥ 3.4).

## Proposed Changes

```mermaid
flowchart LR
    Rmd["article.Rmd + images/*"] --> MakeR["make.R (gnur:4.5.2)"]
    MakeR --> HTML["public/article.html (~30 KB, inline CSS)"]
    MakeR --> Imgs["public/images/*.png + banner.jpg"]
    HTML --> Artifact["GitHub Actions Artefact"]
    Imgs --> Artifact
    Artifact --> PushAssets["Push images to blog-assets branch"]
    PushAssets --> Blogger["Blogger publisher -> frankhjung.blogspot.com"]
```

### Shared R Markdown Build Templates

Empirical testing of `rmarkdown::html_document(self_contained = FALSE)` with
`output_file = "public/article.html"` revealed four behaviours that
[make.R](../files/make.R) must normalise:

1. `rmarkdown` converts relative Markdown image paths (`images/banner.jpg`) into
   **absolute container filesystem paths**
   (`/github/workspace/<article>/images/banner.jpg`) when `output_dir` differs
   from the source directory.
2. `knitr` writes chunk plots to
   `public/<output>_files/figure-html/<chunk>-1.png`.
3. Pandoc emits `<link rel="stylesheet" href="files/article.css" />` instead of
   embedding `<style>...</style>` unless `css = NULL` and an `in_header`
   `<style>` fragment are supplied.
4. On Pandoc >= 3.11, `rmarkdown`'s default MathJax flag emits deprecated
   `--mathjax` warnings unless `--math-method=mathjax` and `mathjax-url` are
   configured explicitly via `pandoc_args`.

#### [make.R](../files/make.R)

- Structure HTML rendering into modular helper functions (`ensure_output_dir`,
  `mathjax_config`, `create_css_header`, `regular_files`, `stage_images`,
  `image_url_prefix`, `rewrite_image_sources`, `validate_image_sources`, and
  `render_html`).
- Render HTML with `self_contained = FALSE`, `css = NULL`, `theme = NULL`,
  `highlight = NULL`, `mathjax_config()`, and an `in_header` temporary file
  wrapping `files/article.css` in `<style>...</style>` so offline styling stays
  self-contained inside the ~30 KB HTML file.
- Compute `files_dir_name` dynamically from `output_file`
  (`<basename>_files`), verify no filename collisions between regular files in
  `images/` and `<out_dir>/<files_dir_name>/figure-html/`, recreate
  `public/images/` cleanly, copy both sets into `public/images/`, and remove
  `<out_dir>/<files_dir_name>/`.
- Rewrite `<img src="...">` attributes in `public/article.html`:
  - **Local builds (`IMAGE_BASE_URL` unset):** Rewrite to relative
    `src="images/<filename>"`, so opening `public/article.html` locally in a
    browser displays all plots and `banner.jpg` offline from `public/images/`.
  - **CI builds (`IMAGE_BASE_URL` set):** Rewrite to
    `src="${IMAGE_BASE_URL}/images/<filename>"` so Blogger loads every image
    over HTTPS.
- Enforce fail-fast invariants after rewriting: abort if any `<img src="...">`
  starts with `/` or contains `<files_dir_name>/` or `article_files/`, or if any
  referenced staged image filename is absent from `public/images/`.
- See [REQ-003](REQ-003-replace-publishing-via-docker.md) for the additional
  post-processing step that strips the dangling `header-attrs.js` `<script>` tag
  and wraps `rmarkdown`'s bare title, subtitle, author, and date headings in
  `<header id="title-block-header">...</header>`.

```r
mathjax_config <- function() {
  if (pandoc_available("3.11")) {
    mathjax_url <- paste0(
      "https://mathjax.rstudio.com/latest/MathJax.js",
      "?config=TeX-AMS-MML_HTMLorMML"
    )
    list(
      mathjax = NULL,
      pandoc_args = c(
        "--math-method=mathjax",
        pandoc_variable_arg("mathjax-url", mathjax_url)
      )
    )
  } else {
    list(mathjax = "default", pandoc_args = NULL)
  }
}

render_html <- function(source_file, output_file) {
  out_dir <- dirname(output_file)
  files_dir_name <- paste0(
    tools::file_path_sans_ext(basename(output_file)),
    "_files"
  )
  css_header <- create_css_header("files/article.css")
  on.exit(unlink(css_header), add = TRUE)

  mj <- mathjax_config()
  render(
    source_file,
    html_document(
      css = NULL,
      theme = NULL,
      highlight = NULL,
      self_contained = FALSE,
      includes = includes(in_header = css_header),
      mathjax = mj$mathjax,
      pandoc_args = mj$pandoc_args
    ),
    output_file = output_file
  )

  img_out_dir <- stage_images(out_dir, files_dir_name)
  img_prefix <- image_url_prefix()
  html_lines <- readLines(output_file, warn = FALSE)
  html_lines <- rewrite_image_sources(html_lines, img_prefix, files_dir_name)
  validate_image_sources(html_lines, img_prefix, img_out_dir, files_dir_name)
  writeLines(html_lines, output_file)
}
```

#### R Markdown Source Files

For [files/article.Rmd](../files/article.Rmd),
[test-rmd/article.Rmd](../test-rmd/article.Rmd), and
[cheltenham-climate/article.Rmd](../cheltenham-climate/article.Rmd):

- Explicitly set `dev = "png"` and `dpi = 150` in `knitr::opts_chunk$set(...)`
  so generated plot filenames are deterministic and charts stay crisp on HiDPI
  displays.
- Hard-link updated [make.R](../files/make.R) and
  [article_rmd.mk](../files/article_rmd.mk) into `cheltenham-climate/` and
  `test-rmd/` only (do not run `make update-links` across older `.Rmd` folders).
  ([REQ-003](REQ-003-replace-publishing-via-docker.md) normalises front-matter
  `tags` sequences in `files/article.Rmd` and `test-rmd/article.Rmd`.)

### Root and Article Makefiles

#### [article_rmd.mk](../files/article_rmd.mk) and [Makefile](../Makefile)

- Keep `make <article>` and `make -C <article>` target interfaces unchanged per
  `makefile-programmer` standards (`public/article.html` remains the target,
  with `public/images/` produced alongside it and cleaned by
  `$(RM) -rf public/`).
- Add `IMAGES := $(wildcard images/*)` as a prerequisite of `article.html` in
  `files/article_rmd.mk` so updated banners re-stage into `public/images/`
  automatically.

### GitHub Actions Publishing Workflow

#### [publish.yml](../.github/workflows/publish.yml)

1. **`build_rmd` job:**
   - Pass `IMAGE_BASE_URL` to the `gnur:4.5.2` container step:

     ```yaml
     - name: build html from rmd
       uses: docker://ghcr.io/frankhjung/gnur:4.5.2
       env:
         IMAGE_BASE_URL: >-
           https://raw.githubusercontent.com/${{ github.repository }}/blog-assets/${{ inputs.article_name }}
       with:
         entrypoint: /usr/bin/make
         args: -B ${{ inputs.article_name }}
     ```

   - Expand `actions/upload-artifact@v7` in `build_rmd` to archive both
     `article.html` and `images/*`:

     ```yaml
     - name: archive article
       uses: actions/upload-artifact@v7
       with:
         name: article
         path: |
           ${{ inputs.article_name }}/public/article.html
           ${{ inputs.article_name }}/public/images/*
     ```

2. **`publish` job:**
   - Grant `permissions: contents: write` on `publish` so `GITHUB_TOKEN` can
     push images to `blog-assets`.
   - Add a `concurrency` group (`publish-blog-assets`,
     `cancel-in-progress: false`) on `publish` to serialise `blog-assets`
     pushes across simultaneous runs.
   - When `images/` is present in the downloaded workflow artefact, check out or
     initialise the orphan `blog-assets` branch, cleanly replace
     `${{ inputs.article_name }}/images/` (`rm -rf` then copy `images/*`),
     commit if changed, and push to `origin blog-assets` **before** running
     `ghcr.io/frankhjung/blogger:1.4`.
   - Keep the `blogger:1.4` step unchanged (`--source-file "article.html"`).
     *(Note: [REQ-003](REQ-003-replace-publishing-via-docker.md) subsequently
     replaces `blogger:1.4` with `scripts/publish-blogger.sh` and gates
     `blog-assets` pushes behind archived-slug and `--preflight` checks.)*

### Documentation

#### [README.md](../README.md)

- Document `public/images/` output for R Markdown builds, the `IMAGE_BASE_URL`
  environment variable, and the `blog-assets` image hosting step in the
  Pipeline Overview diagram and Publishing section.

## Verification Plan

### Automated Tests

1. **Hard-link target folders & local build (`IMAGE_BASE_URL` unset):**

   ```bash
   ln -f files/make.R cheltenham-climate/make.R
   ln -f files/make.R test-rmd/make.R
   ln -f files/article_rmd.mk cheltenham-climate/Makefile
   ln -f files/article_rmd.mk test-rmd/Makefile
   make -B cheltenham-climate
   ls -lh cheltenham-climate/public/ cheltenham-climate/public/images/
   ```

   - Verify `cheltenham-climate/public/article.html` is **< 50 KB** (down from
     2.10 MB), contains `<style type="text/css">`, contains zero `data:image/`
     URIs, and references relative `src="images/..."` paths that all exist in
     `cheltenham-climate/public/images/` (at 1200 px width for `fig.width = 8`,
     `dpi = 150`).
2. **CI URL rewrite simulation (`IMAGE_BASE_URL` set):**

   ```bash
   IMAGE_BASE_URL="https://raw.githubusercontent.com/frankhjung/article-markdown/blog-assets/cheltenham-climate" \
     make -B cheltenham-climate
   grep -n '<img' cheltenham-climate/public/article.html
   ```

   - Verify all 7 `<img>` tags (`banner.jpg` + 6 plots) resolve to the exact
     `https://raw.githubusercontent.com/...` URLs.
3. **Fail-fast invariant & regression checks:**

   ```bash
   Rscript -e "print(lintr::lint('files/make.R'))"
   Rscript -e "print(lintr::lint('cheltenham-climate/article.Rmd'))"
   make -B test-rmd
   ```

   - Verify `make.R` stops with an explicit error when a filename collision,
     unrewritten path, or missing staged image is simulated.

### Manual Verification

1. Open `cheltenham-climate/public/article.html` locally in a browser (built
   without `IMAGE_BASE_URL`) and confirm CSS styling, the banner, and all 6
   charts render cleanly from `public/images/`.
2. Trigger the `publish article` workflow on GitHub Actions for `test-rmd` or
   `cheltenham-climate`, verify `blog-assets` receives `images/*` cleanly, and
   confirm the published post on `https://frankhjung.blogspot.com/` renders all
   images.
