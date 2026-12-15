# Markdown Articles

A reusable project for writing and publishing Markdown (including R Markdown)
articles to Blogger using GitHub Actions.

Each subdirectory contains a single article with a Makefile, images, and
supporting files.

## Pipeline Overview

The publishing pipeline is automated using GitHub Actions and consists of five
jobs with conditional branches:

1. **Validate**: Checks workflow inputs (`article_name` is required whenever
   any override input is provided; empty inputs skip the run cleanly).
2. **Detect**: Validates the Slug via
   [slug-reservation.sh](scripts/slug-reservation.sh) (fail-fast archive
   check), identifies the article type (Markdown or R Markdown) from
   `article.md` or `article.Rmd`, and extracts fallback `title` and `tags` from
   YAML front matter.
3. **Build MD**: Runs when `type=md`, compiles Markdown to HTML with Pandoc
   (embedded base64 images via `--embed-resources`), and uploads the artefact.
4. **Build RMD**: Runs when `type=rmd`, compiles R Markdown to HTML with
   inline CSS, normalised `<header id="title-block-header">` metadata, and
   external `public/images/` files (rewritten to `IMAGE_BASE_URL` in CI), and
   uploads the artefacts.
5. **Publish**: Downloads the artefacts, verifies the slug is not archived,
   runs `scripts/publish-blogger.sh --preflight`, pushes any `.Rmd` `images/*`
   assets to the orphan `blog-assets` branch, and creates or updates a Draft
   Post via the staged native Blogger REST API v3 publisher.

```mermaid
---
config:
  look: handDrawn
---
graph LR
    %% Trigger
    Start(("User Trigger<br/>(workflow_dispatch)")) --> ValidateJob

    %% Job: Validate
    subgraph ValidateJob ["Job: Validate Inputs"]
        direction LR
        InputLogic{"Check Inputs:<br/>Name & Overrides"}

        InputLogic -- "All Empty" --> OutputSkip["Output: build=false"]
        InputLogic -- "Missing Name" --> ExitFail["Exit 1 (Fail)"]
        InputLogic -- "Name Provided" --> OutputBuild["Output: build=true"]
    end

    %% Job: Detect
    subgraph DetectJob ["Job: Detect Type & Metadata"]
        direction LR
        DetectSlug["Step: Verify Slug Not Archived"]
        DetectLogic{"Check Article File"}
        DetectSlug --> DetectLogic
        DetectLogic -- "article.md" --> TypeMD["Output: type=md + Front Matter"]
        DetectLogic -- "article.Rmd" --> TypeRMD["Output: type=rmd + Front Matter"]
        DetectLogic -- "Not Found" --> DetectFail["Exit 1 (Fail)"]
    end

    %% Conditional Logic between Jobs
    OutputSkip -.-> EndSkip([End: Skipped])
    ExitFail --> EndFail([End: Failed])
    OutputBuild ==>|build=true| DetectJob
    DetectFail --> EndFail

    %% Job: Build MD
    subgraph BuildMDJob ["Job: Build MD"]
        direction LR
        StepPandoc["Step: Build (Pandoc)"] --> StepUploadMD[/"Step: Upload Artefact"/]
    end

    %% Job: Build RMD
    subgraph BuildRMDJob ["Job: Build RMD"]
        direction LR
        StepGNUR["Step: Build (GNUR + IMAGE_BASE_URL)"] --> StepUploadRMD[/"Step: Upload HTML & Images"/]
    end

    TypeMD ==>|type=md| BuildMDJob
    TypeRMD ==>|type=rmd| BuildRMDJob

    %% Job: Publish
    subgraph PublishJob ["Job: Publish Draft"]
        direction LR
        StepDownload[/"Step: Download Artefacts"/]
        StepSlug["Step: Check Slug Not Archived"]
        StepPreflight["Step: Pre-flight (Payload & Blogger)"]
        StepAssets["Step: Push blog-assets (if images)"]
        StepBlogger["Step: Publish Draft (publish-blogger.sh)"]

        StepDownload --> StepSlug --> StepPreflight --> StepAssets --> StepBlogger
    end

    %% End State
    StepUploadMD ==>|build_md success| StepDownload
    StepUploadRMD ==>|build_rmd success| StepDownload
    StepBlogger --> EndSuccess((End: Success))

    %% Styling
    classDef green fill:#e1f5fe,stroke:#01579b,stroke-width:2px;
    classDef red fill:#ffebee,stroke:#b71c1c,stroke-width:2px;
    classDef yellow fill:#fffde7,stroke:#fbc02d,stroke-width:2px;

    class Start,EndSuccess green;
    class EndFail red;
    class EndSkip yellow;
```

## Project Structure

```text
markdown/
├── LICENSE                   # Project license
├── Makefile                  # Top level build rules
├── files/                    # Shared resources
│   ├── article.css           # HTML styling
│   ├── article.md            # Template Markdown content
│   ├── article.Rmd           # Template R Markdown content
│   ├── article_md.mk         # Template Markdown build rules
│   ├── article_rmd.mk        # Template R Markdown build rules
│   ├── make.R                # R script for rendering Rmd
│   ├── preamble.tex          # PDF preamble
│   ├── puppeteer.json        # Puppeteer config for Mermaid CLI
│   └── theme.xml             # Blogger template XML
├── images/                   # Shared images (if used)
│   └── banner.jpg            # Template banner image
├── docs/                     # Project docs (REQ-*, GLOSSARY.md)
├── scripts/
│   ├── blogger/
│   │   ├── payload.sh        # Pure payload extraction/validation/build stage
│   │   ├── plan.sh           # Pure publish-plan decision stage
│   │   └── client.sh         # Effectful OAuth/Blogger execution stage
│   ├── publish-blogger.sh    # Thin CLI facade over staged publisher modules
│   ├── slug-reservation.sh   # Shared archived-slug reservation checks
│   └── tests/
│       ├── test-blogger-payload.sh   # Payload stage offline unit tests
│       ├── test-blogger-plan.sh      # Publish-plan stage offline unit tests
│       ├── test-rmd-payload.sh       # End-to-end Rmd render to payload test
│       ├── test-rmd-pipeline.R       # R Markdown transform pipeline unit tests
│       └── test-slug-reservation.sh  # Slug reservation integration tests
├── <article>/                # Article subfolder
│   ├── article.md|.Rmd       # Main content
│   ├── Makefile              # Article build rules (hard link to template)
│   ├── make.R                # [IF Rmd] R script for rendering
│   ├── docs/                 # [OPTIONAL] Supporting documents for article
│   ├── files/                # Hard links to shared files
│   ├── images/               # Article images
│   └── [public/]             # Build output for article HTML and PDF files
└── .github/workflows/
    ├── ci.yml                # Automated lint and offline test CI pipeline
    └── publish.yml           # Blogger publishing pipeline
```

The `<article>/public/` folder is generated by the build process and contains
the final HTML and PDF outputs for that article. It gets removed on `make clean`
or `make <article>-clean`.

## Creating a New Article

Use the `new-article` Makefile target to automate the folder creation:

### Create a Markdown Article

```bash
make new-article name=my-article
```

### Create an R Markdown Article

```bash
make new-article name=my-rmd-article type=rmd
```

This will create the folder structure with the necessary files and hard links.
`make new-article` validates the Slug (lowercase kebab-case, no `-assets`
suffix) and checks archive reservations via
[slug-reservation.sh](scripts/slug-reservation.sh), allowing offline drafting
with a warning while still enforcing local tag checks.

## Building Locally

Build a specific article (HTML only):

```bash
make consciousness
```

Or build directly in the article folder:

```bash
cd consciousness
# HTML is the default target
make
```

This generates:

- `public/article.html` — standalone HTML article (for R Markdown builds, CSS is
  inlined while charts and static images are written to `public/images/`)
- `public/images/` — generated `knitr` PNG plots and staged `images/*` assets
  for R Markdown HTML builds

Set `IMAGE_BASE_URL` before running `make` to rewrite R Markdown `<img src>`
paths to a hosted prefix (`${IMAGE_BASE_URL}/images/<file>`) instead of
relative `images/<file>`.

To also build a PDF version:

```bash
cd consciousness
make pdf
```

This generates:

- `public/consciousness.pdf` — PDF article

Update shared file hard links for all articles:

```bash
make update-links
```

Clean build artefacts:

```bash
make consciousness-clean
# or
make clean  # cleans all articles' generated public folders
```

## Blog Images

Images for the blog post should be placed in the article's `images/` folder.

### Convert and Annotate

Blogger enforces a practical ~1 MB limit on Post Payloads. Markdown builds embed
images inline as base64, so compress banners locally with `make image-resize`
first, then apply author and copyright EXIF metadata with `make image-annotate`
(stripping metadata during resize prevents EXIF bloat from surviving, while
annotating afterwards preserves copyright attribution):

```bash
make image-resize image=antibiotics/images/banner.png
make image-annotate image=antibiotics/images/banner.jpg
```

Equivalent commands run by those targets:

```bash
magick banner.png -resize '1600x>' -strip -quality 82 banner.jpg
YEAR=$(date +%Y)
exiftool -overwrite_original -Copyright="© Frank H Jung $YEAR" -Artist="Frank H Jung" banner.jpg
```

Display metadata for verification:

```bash
exiftool banner.jpg
```

## Publishing to Blogger

The GitHub Actions [workflow](.github/workflows/publish.yml) publishes Articles
to Google Blogger as **Draft Posts** only via
[publish-blogger.sh](scripts/publish-blogger.sh). Automated publishing never
publishes a Post live and aborts if a matching Live Post or Scheduled Post (or
duplicate Draft Post) already exists; review and publish Draft Posts manually
in the Blogger UI. It employs conditional validation for inputs:

- **All inputs empty**: The workflow exits successfully and skips the build.
- **Override without `article_name`**: Fails validation.
- **`article_name` provided**: Resolves `title` and `tags` from YAML front
  matter unless overridden by optional `article_title` or `article_labels`.

### Trigger the Workflow

1. Go to **Actions** → **publish article**
2. Click **Run workflow**
3. Enter the inputs:
   - **Article folder name** (`article_name`, required; e.g., `consciousness`)
   - **Article title** (`article_title`, optional override of front-matter
     `title`)
   - **Comma-separated list of labels** (`article_labels`, optional override of
     front-matter `tags`)
4. Click **Run workflow**

### Local Testing and Post Payloads

Both `.md` (embedded base64 images via `--embed-resources`) and `.Rmd`
(external `blog-assets` images) builds produce a standalone
`public/article.html` Compiled Article for local review. When publishing,
`scripts/publish-blogger.sh` orchestrates three staged modules:

- `scripts/blogger/payload.sh` (pure): strips embedded `<style>` blocks and
  duplicate `<header id="title-block-header">` metadata, keeps external HTTPS
  `<head>` scripts plus `<body>` content, validates tag `src` constraints, and
  enforces the `1,000,000`-byte Post Payload limit
- `scripts/blogger/plan.sh` (pure): converts exact-title match records into a
  deterministic Publish Plan (`create`, `update`, or `abort`)
- `scripts/blogger/client.sh` (effectful): handles OAuth exchange, paginated
  title scans, bounded retries, and Draft `POST`/`PATCH` calls

The final request body always sends an explicit `"labels": [...]` JSON array:

```bash
# Offline inspection of the extracted JSON Post Payload
scripts/publish-blogger.sh --dry-run \
  --source-file test-md/public/article.html \
  --title "Title Here" \
  --labels "test"

# Live Blogger check (no writes) requiring BLOGGER_* environment variables
scripts/publish-blogger.sh --preflight \
  --source-file test-md/public/article.html \
  --title "Title Here" \
  --labels "test"
```

### Offline Stage Tests

Run shell lint/format checks and offline unit/integration tests via Make or
directly:

```bash
make check
make test
make test-shell
make test-rmd-pipeline
make test-rmd-roundtrip

# Or run individual stage tests directly
bash scripts/tests/test-blogger-payload.sh
bash scripts/tests/test-blogger-plan.sh
Rscript scripts/tests/test-rmd-pipeline.R
bash scripts/tests/test-rmd-payload.sh  # requires rmarkdown
```

### External R Markdown Images (`blog-assets`)

R Markdown builds keep charts and banners external instead of base64-encoding
them inside `article.html`:

- `build_rmd` sets `IMAGE_BASE_URL` to
  `https://raw.githubusercontent.com/<owner>/<repo>/blog-assets/<article>` and
  archives `public/article.html` plus `public/images/*`.
- `publish` serialises runs under the `publish-blog-assets` concurrency group,
  runs `slug-reservation.sh assert` in both `detect` (fail-fast) and `publish`
  (authoritative pre-mutation guard), passes
  `scripts/publish-blogger.sh --preflight` before mutating `blog-assets`,
  replaces `<article>/images/` cleanly, and creates or updates the Draft Post.
- Local builds without `IMAGE_BASE_URL` use relative `src="images/<file>"`
  paths so `public/article.html` opens offline from `public/images/`.

### Required Secrets

Configure these in **Settings** → **Secrets and variables** → **Actions**
(passed to `scripts/publish-blogger.sh` via environment variables; local runs
also accept unprefixed `BLOG_ID`, `CLIENT_ID`, `CLIENT_SECRET`, and
`REFRESH_TOKEN`):

| Secret                  | Description                                    |
| ----------------------- | ---------------------------------------------- |
| `BLOGGER_BLOG_ID`       | Your Blogger blog identifier                   |
| `BLOGGER_CLIENT_ID`     | Google OAuth Client ID from Cloud Console      |
| `BLOGGER_CLIENT_SECRET` | Google OAuth Client Secret                     |
| `BLOGGER_REFRESH_TOKEN` | Long-term token for non-interactive API access |

See
[Blogger API documentation](https://developers.google.com/blogger/docs/3.0/using)
and [refresh_token.md](docs/refresh_token.md) for setup instructions.

## Docker Images

The pipeline uses two Docker images for reproducible document compilation:

### Pandoc (GHCR)

Used to build HTML articles from Markdown.

```bash
# Pull image
docker pull ghcr.io/frankhjung/pandoc:3.11
```

### GNUR (GHCR)

Used to build HTML articles from R Markdown.

```bash
# Pull image
docker pull ghcr.io/frankhjung/gnur:4.6.2
```

## Mermaid Diagrams

Mermaid diagrams can be included in an article.

### Install

To use the Mermaid CLI tool, install
[mermaid-js/mermaid-cli](https://www.npmjs.com/package/@mermaid-js/mermaid-cli):

```bash
# Install mermaid-cli globally via npm
npm install -g @mermaid-js/mermaid-cli
```

### Usage

```bash
# Generate a PNG image from a Mermaid diagram
mmdc -i input.mmd -o output.png
```

## Dependencies

- [Blogger API](https://developers.google.com/blogger/docs/3.0/using) —
  publishing platform
- [GitHub Actions](https://github.com/features/actions) — workflow automation
- [GNU Make](https://www.gnu.org/software/make/) — build tool
- [Mermaid CLI](https://www.npmjs.com/package/@mermaid-js/mermaid-cli) — Mermaid
  diagram conversion
  - also requires `librsvg2-bin` for rendering PDFs
  - also requires a Chrome browser installed
- [Pandoc](https://pandoc.org/) — document conversion
- [R Markdown](https://rmarkdown.rstudio.com/) — R document conversion
- [xml2](https://xml2.r-lib.org/) (`libxml2-dev`) — DOM parsing and validation
  for R Markdown HTML transforms
- [XeLaTeX](https://tug.org/xetex/) — PDF generation (via TeX Live)

## My WordPuzzle Solver Implementations

- [Clojure](https://github.com/frankhjung/clojure-wordpuzzle)
- [Flutter](https://github.com/frankhjung/haskell-wordpuzzle)
- [Go](https://github.com/frankhjung/go-wordpuzzle)
- [Haskell](https://github.com/frankhjung/haskell-wordpuzzle)
- [Java](https://github.com/frankhjung/java-wordpuzzle)
- [Kotlin](https://github.com/frankhjung/kotlin-wordpuzzle)
- [Python](https://github.com/frankhjung/python-wordpuzzle)

## Archiving Articles

To retire completed Articles from `main` while preserving history and external
`blog-assets` images, run `make archive` from a clean `main` branch. Archiving
permanently reserves the Article slug (`make new-article` and `publish.yml`
reject slugs with existing `archive/<article>` or `archive/<article>-assets`
tags) via [slug-reservation.sh](scripts/slug-reservation.sh), and leaves
`<article>/images/` intact on `blog-assets` so Live Posts continue rendering
images cleanly:

```bash
make archive name=<article>
```

`make archive` checks that `HEAD` is on `main` with a clean working tree,
creates local archive reservation tags through
[slug-reservation.sh](scripts/slug-reservation.sh) (`archive/<article>` on
`main`, plus `archive/<article>-assets` when `<article>/` exists on
`origin/blog-assets`), deletes `<article>/` from `main`, and atomically pushes
`main` and the created tag refs together.

Optionally export standalone read-only tarballs:

```bash
article="name"  # Replace with your archived article name
git archive --format=tar.gz -o "./archives/${article}.tar.gz" \
  "archive/${article}" "$article"
git archive --format=tar.gz -o "./archives/${article}-assets.tar.gz" \
  "archive/${article}-assets" "$article"
```

To list articles in reverse date order you can use the following command:

```bash
# full path
find . -type f -name 'article.*md' -exec ls -lt {} +

# with just directory name
find * -type f -name 'article.*md' -printf '%TY-%Tm-%Td %TH:%TM %h\n' | sort -r
```

To restore for read-only inspection later:

```bash
git checkout archive/article-2026
# You're in detached HEAD — browse freely, can't commit back
```
