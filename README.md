# Markdown Articles

A reusable project for writing, building, and publishing Markdown and R Markdown
Articles to Google Blogger using GNU Make and GitHub Actions.

Each subdirectory holds one self-contained Article (manuscript, build rules,
images, and optional supporting files) that shares common templates and tooling
from the repository root. For canonical domain terms used throughout this
document, see [docs/GLOSSARY.md](docs/GLOSSARY.md).

## How the Project Is Organised

The repository separates **authoring** (per-Article folders), **compilation**
(containerised Pandoc and R Markdown builds), and **publishing** (staged
planning, asset sync, and Blogger REST API v3 upload). Across scripts and R
build code, **Pure Stages** (validation, DOM transforms, manifest checks, and
plan decisions) are isolated from **Effectful Stages** (rendering, Git pushes,
OAuth exchanges, and Blogger API calls) so core logic is testable offline.

| Component | Role | Function |
| :--- | :--- | :--- |
| [Makefile](Makefile) | Orchestration | Creates Articles, builds HTML/PDF, resizes/annotates images, archives Articles, and runs lint/test suites |
| [config/runtimes.json](config/runtimes.json) | Runtime Policy | Single source of truth for pinned Pandoc and GNU R container tags verified against workflows |
| [files/article_md.mk](files/article_md.mk) | MD Build Rules | Hard-linked into `.md` Articles; renders HTML via Pandoc (`--embed-resources`, `--math-method=mathml`), PDF via XeLaTeX, and Mermaid PNGs |
| [files/article_rmd.mk](files/article_rmd.mk) | Rmd Build Rules | Hard-linked into `.Rmd` Articles; delegates HTML and PDF builds to `make.R` and Mermaid rendering to `mmdc` |
| [files/make.R](files/make.R) | Transform Pipeline | Compiles `.Rmd` via `rmarkdown`, stages static and `knitr` images, normalises DOM via `xml2`, and enforces the Validation Gate |
| [files/theme.xml](files/theme.xml) | Theme Template | Minimal Layouts v3 Blogger XML template uploaded via the Blogger UI; governs site widgets, system typography, and Post Payload styling |
| [scripts/publish_plan.py](scripts/publish_plan.py) | Pure Stage | Resolves the Build Plan from dispatch inputs and YAML front matter, writes/verifies `manifest.json`, and checks Runtime Policy drift |
| [scripts/slug-reservation.sh](scripts/slug-reservation.sh) | Guard & Archival | Validates lowercase kebab-case Slugs, blocks reuse of archived Slugs, and records `archive/<slug>` tags |
| [scripts/publish-assets.sh](scripts/publish-assets.sh) | Effectful Stage | Syncs staged `.Rmd` images into `<slug>/images/` on the orphan `blog-assets` Asset Branch without force-pushing |
| [scripts/publish-blogger.sh](scripts/publish-blogger.sh) | Publisher Facade | Thin CLI orchestrating `payload.sh`, `plan.sh`, and `client.sh` for `--dry-run`, `--preflight`, and Draft Post upserts |
| [scripts/blogger/payload.sh](scripts/blogger/payload.sh) | Pure Stage | Extracts the Post Payload (body minus styles/title header, plus HTTPS head scripts) and enforces the 1,000,000-byte limit |
| [scripts/blogger/plan.sh](scripts/blogger/plan.sh) | Pure Stage | Computes a deterministic Publish Plan (`create`, `update`, or `abort`) from exact-title Blogger match records |
| [scripts/blogger/client.sh](scripts/blogger/client.sh) | Effectful Stage | Exchanges OAuth 2.0 refresh tokens, scans paginated posts, retries HTTP 429/5xx, and sends Draft `POST`/`PATCH` calls |
| [publish.yml](.github/workflows/publish.yml) | Publish Workflow | Four-job GitHub Actions pipeline (`plan`, `build_md`, `build_rmd`, `publish`) that publishes Draft Posts to Blogger |
| [ci.yml](.github/workflows/ci.yml) | CI Workflow | Runs Bash, Python, Runtime Policy, and R Markdown lint and offline unit/round-trip tests on changes |

## Building Articles: Component Diagrams

Both Article types share the same root `make <slug>` entrypoint and produce a
standalone `public/article.html` Compiled Article for local preview, but they
differ in how images and DOM normalisation are handled.

### Markdown Article Build

Markdown Articles compile directly through Pandoc with `--embed-resources`,
inlining [files/article.css](files/article.css) and base64-encoding local
`images/*` into a single self-contained `public/article.html`.

```mermaid
flowchart LR
    subgraph Sources ["Article Folder ({slug}/)"]
        MD["article.md<br/>(YAML front matter + GFM)"]
        Imgs["images/*<br/>(banner.jpg, diagrams)"]
        MMD["files/*.mmd<br/>(optional Mermaid)"]
        CSS["files/article.css<br/>(hard-linked)"]
        Tex["files/preamble.tex<br/>(hard-linked)"]
    end

    subgraph Build ["Build Orchestration (Makefile -> files/article_md.mk)"]
        MMDC["mmdc + puppeteer.json<br/>(make mermaid)"]
        Date["update-date<br/>(sed front-matter date)"]
        PandocHTML["Pandoc HTML5<br/>(--from=gfm --embed-resources<br/>--standalone --css)"]
        PandocPDF["Pandoc + XeLaTeX<br/>(make pdf)"]
    end

    subgraph Outputs ["Generated Files ({slug}/public/)"]
        HTML["public/article.html<br/>(standalone HTML, base64 images)"]
        PDF["public/{slug}.pdf<br/>(optional PDF)"]
    end

    subgraph CIWrap ["CI Packaging (build_md in pandoc:3.11)"]
        Manifest["scripts/publish_plan.py<br/>write-manifest"]
        Artefact[/"Build Artefact:<br/>article.html + manifest.json"/]
    end

    MMD -.-> MMDC -.-> Imgs
    MD --> Date --> PandocHTML
    Imgs --> PandocHTML
    CSS --> PandocHTML
    PandocHTML --> HTML

    MD -.-> PandocPDF
    Tex -.-> PandocPDF
    PandocPDF -.-> PDF

    HTML --> Manifest --> Artefact
```

Key steps during `make <slug>` for a Markdown Article:

1. Root [Makefile](Makefile) delegates to `<slug>/Makefile` (hard-linked to
   [files/article_md.mk](files/article_md.mk)), running `update-date` followed
   by the default `article.html` target.
2. Pandoc converts GitHub-Flavoured Markdown (`article.md`) to standalone HTML5
   with embedded CSS, native MathML (`--math-method=mathml`), and base64-encoded
   images (`public/article.html`).
3. Optional `make mermaid` renders `files/*.mmd` diagrams into `images/*.png`
   before HTML generation; `make pdf` compiles `public/<slug>.pdf` via XeLaTeX.
4. In GitHub Actions (`build_md`), compilation runs inside
   `ghcr.io/frankhjung/pandoc:3.11`, after which
   [scripts/publish_plan.py](scripts/publish_plan.py) writes
   `public/manifest.json` so `article.html` and `manifest.json` are uploaded as
   an immutable Build Artefact.

### R Markdown Article Build

R Markdown Articles often generate multiple `ggplot2` plots that would exceed
Blogger's ~1 MB Post Payload ceiling if base64-encoded. Instead,
[files/make.R](files/make.R) implements a staged Transform Pipeline that keeps
images external in `public/images/` while inlining CSS and normalising the DOM
with `xml2`.

```mermaid
flowchart LR
    subgraph Sources ["Article Folder ({slug}/)"]
        Rmd["article.Rmd<br/>(YAML + R chunks + maths)"]
        Imgs["images/*<br/>(static banner/assets)"]
        CSS["files/article.css<br/>(hard-linked)"]
        Env["IMAGE_BASE_URL<br/>(optional CI env var)"]
    end

    subgraph MakeR ["Transform Pipeline (files/make.R via files/article_rmd.mk)"]
        Render["1. Effectful Render<br/>rmarkdown::render<br/>(self_contained=FALSE,<br/>inline CSS, MathJax)"]
        Stage["2. Image Staging<br/>stage_images()<br/>(static + knitr PNGs,<br/>collision check)"]
        Transform["3. Pure DOM Transform<br/>transform_rmd_dom() via xml2<br/>(drop header-attrs.js,<br/>wrap title-block-header,<br/>rewrite img src)"]
        Gate["4. Pure Validation Gate<br/>validate_rmd_dom()<br/>(single body/header,<br/>no local/missing imgs)"]
        Commit["5. Atomic Commit<br/>rename staged files into public/"]
    end

    subgraph Outputs ["Generated Files ({slug}/public/)"]
        HTML["public/article.html<br/>(inline CSS, external img src)"]
        PubImgs["public/images/*<br/>(banner + knitr PNGs)"]
    end

    subgraph CIWrap ["CI Packaging (build_rmd in gnur:4.6.2)"]
        Manifest["scripts/publish_plan.py<br/>write-manifest"]
        Artefact[/"Build Artefact:<br/>article.html + manifest.json<br/>+ images/*"/]
    end

    Rmd --> Render
    CSS --> Render
    Render --> Stage
    Imgs --> Stage
    Stage --> Transform
    Env --> Transform
    Transform --> Gate --> Commit
    Commit --> HTML
    Commit --> PubImgs

    HTML --> Manifest
    PubImgs --> Manifest
    Manifest --> Artefact
```

Key stages inside [files/make.R](files/make.R) when building `article.html`:

1. **Controlled render (Effectful):** Renders `article.Rmd` inside a temporary
   staging directory with `self_contained = FALSE`, inlined
   [files/article.css](files/article.css), and Pandoc 3.11+ MathJax flags.
2. **Image staging (Effectful):** Merges static `images/*` files and generated
   `knitr` plots (`figure-html/*`) into `<stage>/images/`, aborting if any
   filenames collide.
3. **DOM normalisation (Pure):** Parses staged HTML with `xml2`, removes
   `header-attrs.js`, wraps leading metadata headings inside
   `<header id="title-block-header">`, and rewrites managed `<img>` sources to
   relative `images/<file>` locally or `${IMAGE_BASE_URL}/images/<file>` in CI.
4. **Validation Gate (Pure):** Fails closed unless the DOM has exactly one
   `<body>` and one `title-block-header`, zero `header-attrs.js` scripts, zero
   unrewritten local paths, and every managed image present on disk.
5. **Atomic commit (Effectful):** Replaces `public/images/` and writes
   `public/article.html` only after validation passes. Running `make pdf`
   renders `public/<slug>.pdf` via `rmarkdown::pdf_document` with
   [files/preamble.tex](files/preamble.tex).

## Publishing Pipeline Overview

The GitHub Actions workflow ([publish.yml](.github/workflows/publish.yml))
automates planning, building, asset hosting, and Draft Post publication across
four jobs:

1. **Plan (`plan`)**: Calls `python3 scripts/publish_plan.py plan` to validate
   dispatch inputs (skipping cleanly if all inputs are empty), validate the
   Slug, detect `article.md` or `article.Rmd`, resolve fallback `title` and
   `tags` from YAML front matter, and verify the Slug is not archived via
   [scripts/slug-reservation.sh](scripts/slug-reservation.sh).
2. **Build MD (`build_md`)**: Runs when `type=md`, builds HTML inside
   `ghcr.io/frankhjung/pandoc:3.11`, writes `public/manifest.json` via
   `scripts/publish_plan.py write-manifest`, and uploads the Build Artefact
   (`article.html` and `manifest.json`).
3. **Build RMD (`build_rmd`)**: Runs when `type=rmd`, builds HTML and external
   `public/images/*` inside `ghcr.io/frankhjung/gnur:4.6.2` with
   `IMAGE_BASE_URL` pointing to `blog-assets`, writes `public/manifest.json`,
   and uploads the Build Artefact (`article.html`, `manifest.json`, and
   `images/*`).
4. **Publish (`publish`)**: Serialised under the `publish-blog-assets`
   concurrency group. Downloads the Build Artefact, checks out repository
   tooling, verifies `manifest.json` via
   `scripts/publish_plan.py verify-manifest`, re-checks Slug reservation, runs
   `scripts/publish-blogger.sh --preflight` before any remote write, syncs
   `images/*` to `blog-assets` via
   [scripts/publish-assets.sh](scripts/publish-assets.sh) when `has_images` is
   `true`, and creates or updates the Draft Post via
   [scripts/publish-blogger.sh](scripts/publish-blogger.sh).

```mermaid
---
config:
  look: handDrawn
---
graph LR
    Start(("User Trigger<br/>(workflow_dispatch)")) --> PlanJob

    subgraph PlanJob ["Job: Plan (plan)"]
        direction LR
        ResolvePlan["publish_plan.py plan<br/>(Validate Inputs, Detect Type,<br/>Parse YAML Front Matter)"]
        PlanDecision{"Build Plan"}
        SlugFast["slug-reservation.sh assert<br/>(Fail-Fast Check)"]

        ResolvePlan --> PlanDecision
        PlanDecision -- "All Empty" --> OutputSkip["build=false"]
        PlanDecision -- "Invalid" --> PlanFail["Exit 1 (Fail)"]
        PlanDecision -- "md / rmd" --> SlugFast
    end

    OutputSkip -.-> EndSkip([End: Skipped])
    PlanFail --> EndFail([End: Failed])

    subgraph BuildMDJob ["Job: Build MD (build_md)"]
        direction LR
        StepPandoc["make -B {slug}<br/>(pandoc:3.11)"]
        StepManMD["publish_plan.py<br/>write-manifest"]
        StepUploadMD[/"Upload Build Artefact<br/>(article.html, manifest.json)"/]

        StepPandoc --> StepManMD --> StepUploadMD
    end

    subgraph BuildRMDJob ["Job: Build RMD (build_rmd)"]
        direction LR
        StepGNUR["make -B {slug}<br/>(gnur:4.6.2 + IMAGE_BASE_URL)"]
        StepManRMD["publish_plan.py<br/>write-manifest"]
        StepUploadRMD[/"Upload Build Artefact<br/>(article.html, manifest.json, images/*)"/]

        StepGNUR --> StepManRMD --> StepUploadRMD
    end

    SlugFast ==>|type=md| BuildMDJob
    SlugFast ==>|type=rmd| BuildRMDJob

    subgraph PublishJob ["Job: Publish Draft (publish)"]
        direction LR
        StepDownload[/"Download Build Artefact"/]
        StepVerify["publish_plan.py<br/>verify-manifest"]
        StepSlug["slug-reservation.sh assert<br/>(Authoritative Guard)"]
        StepPreflight["publish-blogger.sh<br/>--preflight"]
        StepAssets["publish-assets.sh<br/>(if has_images=true)"]
        StepBlogger["publish-blogger.sh<br/>(Upsert Draft Post)"]

        StepDownload --> StepVerify --> StepSlug --> StepPreflight --> StepAssets --> StepBlogger
    end

    StepUploadMD ==>|build_md success| StepDownload
    StepUploadRMD ==>|build_rmd success| StepDownload
    StepBlogger --> EndSuccess((End: Draft Ready))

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
├── LICENSE                        # Project license
├── Makefile                       # Root build, scaffolding, archival, and test rules
├── config/
│   └── runtimes.json              # Authoritative Runtime Policy container tags
├── files/                         # Shared resources (hard-linked into Articles)
│   ├── article.css                # HTML styling for local Compiled Articles
│   ├── article.md                 # Template Markdown manuscript
│   ├── article.Rmd                # Template R Markdown manuscript
│   ├── article_md.mk              # Template Markdown build rules
│   ├── article_rmd.mk             # Template R Markdown build rules
│   ├── make.R                     # Staged R Markdown Transform Pipeline
│   ├── preamble.tex               # LaTeX PDF preamble
│   ├── puppeteer.json             # Puppeteer config for Mermaid CLI
│   └── theme.xml                  # Blogger template XML
├── images/                        # Shared template assets
│   └── banner.jpg                 # Default banner image
├── docs/                          # Requirements (REQ-*), GLOSSARY.md, guides
├── scripts/
│   ├── blogger/
│   │   ├── payload.sh             # Pure Post Payload extraction and validation
│   │   ├── plan.sh                # Pure Publish Plan decision logic
│   │   └── client.sh              # Effectful OAuth/Blogger REST API v3 client
│   ├── publish_plan.py            # Pure Build Plan, manifest, and Runtime Policy CLI
│   ├── publish-assets.sh          # Effectful blog-assets Asset Branch sync script
│   ├── publish-blogger.sh         # Thin Publisher Facade CLI
│   ├── slug-reservation.sh        # Shared Slug validation and archive tag guard
│   └── tests/
│       ├── test_publish_plan.py       # Build Plan, manifest, and version checks
│       ├── test-blogger-payload.sh    # Payload stage offline unit tests
│       ├── test-blogger-plan.sh       # Publish Plan stage offline unit tests
│       ├── test-publish-assets.sh     # Asset Branch sync integration tests
│       ├── test-rmd-payload.sh        # End-to-end Rmd render to payload test
│       ├── test-rmd-pipeline.R        # R Markdown Transform Pipeline unit tests
│       └── test-slug-reservation.sh   # Slug reservation integration tests
├── <article>/                     # Self-contained Article subfolder (<slug>/)
│   ├── article.md|.Rmd            # Main manuscript with YAML front matter
│   ├── Makefile                   # Hard link to article_md.mk or article_rmd.mk
│   ├── make.R                     # [IF Rmd] Hard link to files/make.R
│   ├── docs/                      # [OPTIONAL] Supporting documents
│   ├── files/                     # Hard links to shared files/ resources
│   ├── images/                    # Article images and rendered diagrams
│   └── [public/]                  # Generated HTML, images/, manifest.json, PDF
└── .github/workflows/
    ├── ci.yml                     # Automated lint and offline test CI pipeline
    └── publish.yml                # Blogger Draft Post publishing pipeline
```

The `<article>/public/` folder is generated by the build process and contains
the Compiled Article (`article.html`), optional staged `images/`, CI
`manifest.json`, and optional PDF output. It is removed by `make clean` or
`make <article>-clean`.

## Creating a New Article

Use the `new-article` Makefile target to scaffold a new Article folder and
switch to a matching Git branch:

### Create a Markdown Article

```bash
make new-article name=my-article
```

### Create an R Markdown Article

```bash
make new-article name=my-rmd-article type=rmd
```

`make new-article` validates the Slug (lowercase kebab-case, no `-assets`
suffix) and checks archive reservations via
[scripts/slug-reservation.sh](scripts/slug-reservation.sh), allowing offline
drafting with a warning while still enforcing local tag checks.

## Building Locally

HTML is the default output target for both Markdown (`.md`) and R Markdown
(`.Rmd`) Articles. PDF rendering is also supported locally, whereas the GitHub
Actions workflow ([publish.yml](.github/workflows/publish.yml)) builds HTML
only.

### Building HTML (Default)

Build a specific Article to HTML from the repository root:

```bash
make consciousness
```

Or build directly inside the Article folder:

```bash
cd consciousness
# HTML is the default target
make
```

This generates:

- `public/article.html` — standalone Compiled Article for offline browser
  preview (Markdown embeds images as base64; R Markdown inlines CSS and links
  external files in `public/images/`)
- `public/images/` — generated `knitr` PNG plots and staged `images/*` assets
  for R Markdown HTML builds

Set `IMAGE_BASE_URL` before running `make` to rewrite R Markdown `<img src>`
paths to a hosted HTTPS prefix (`${IMAGE_BASE_URL}/images/<file>`) instead of
relative `images/<file>`.

### Building PDF (Local Only)

PDF output is intended for local reading and archival only; it is not built or
uploaded by the GitHub Actions publishing pipeline.

Render an Article to PDF from the repository root (also runs `update-date` on
Markdown Articles):

```bash
make consciousness output=pdf
```

Or render directly inside the Article folder (skips `update-date`):

```bash
cd consciousness
make pdf
```

Both commands work for Markdown (`.md`) and R Markdown (`.Rmd`) Articles and
write `<article>/public/<article>.pdf` (for example,
`consciousness/public/consciousness.pdf`):

- **Markdown (`.md`):** Rendered via `pandoc` with `--pdf-engine=xelatex`,
  `--toc`, and [files/preamble.tex](files/preamble.tex). Requires local
  `pandoc` and `xelatex` (TeX Live).
- **R Markdown (`.Rmd`):** Rendered via [files/make.R](files/make.R) using
  `rmarkdown::pdf_document` (`toc = TRUE`, `toc_depth = 3`,
  `fig_crop = FALSE`) with [files/preamble.tex](files/preamble.tex) and
  `pdflatex`. Requires local GNU R with `rmarkdown` (plus Article packages
  such as `ggplot2`) and `pdflatex` (TeX Live).

### Updating Shared Links and Cleaning

Update shared file hard links across all active Articles:

```bash
make update-links
```

Clean generated files:

```bash
make consciousness-clean
# or
make clean  # cleans all articles' generated public folders
```

## Blog Images

Place images for an Article in `<article>/images/`.

### Convert and Annotate

Blogger enforces a practical ~1 MB limit on Post Payloads. Because Markdown
builds embed images inline as base64, compress banners locally with
`make image-resize` first, then apply author and copyright EXIF metadata with
`make image-annotate` (stripping metadata during resize removes EXIF bloat,
while annotating afterwards preserves attribution):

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

The GitHub Actions workflow ([publish.yml](.github/workflows/publish.yml))
publishes Articles to Google Blogger as **Draft Posts** only via
[scripts/publish-blogger.sh](scripts/publish-blogger.sh). Automated publishing
never publishes a Post live and aborts if a matching Live Post, Scheduled Post,
or duplicate Draft Post already exists; review and publish Draft Posts manually
in the Blogger UI.

Input handling in the `plan` job (`scripts/publish_plan.py plan`):

- **All inputs empty**: Emits `build=false` and skips the workflow cleanly.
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

When publishing, [scripts/publish-blogger.sh](scripts/publish-blogger.sh)
orchestrates three staged modules:

- [scripts/blogger/payload.sh](scripts/blogger/payload.sh) (Pure Stage): strips
  embedded `<style>` blocks and duplicate `<header id="title-block-header">`
  metadata, retains external HTTPS `<head>` scripts plus `<body>` content,
  validates tag `src` constraints, and enforces the `1,000,000`-byte Post
  Payload limit
- [scripts/blogger/plan.sh](scripts/blogger/plan.sh) (Pure Stage): converts
  exact-title match records into a deterministic Publish Plan (`create`,
  `update`, or `abort`)
- [scripts/blogger/client.sh](scripts/blogger/client.sh) (Effectful Stage):
  handles OAuth 2.0 token exchange, paginated title scans, bounded HTTP 429/5xx
  retries, and Draft `POST`/`PATCH` requests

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

### External R Markdown Images (`blog-assets`)

R Markdown builds keep charts and banners external on the orphan `blog-assets`
Asset Branch instead of base64-encoding them inside `article.html`:

- `build_rmd` sets `IMAGE_BASE_URL` to
  `https://raw.githubusercontent.com/<owner>/<repo>/blog-assets/<slug>` and
  bundles `article.html`, `manifest.json`, and `images/*` into the Build
  Artefact.
- `publish` serialises runs under `publish-blog-assets`, verifies
  `manifest.json` via `scripts/publish_plan.py verify-manifest`, re-checks Slug
  reservation via `scripts/slug-reservation.sh assert`, passes
  `scripts/publish-blogger.sh --preflight` before mutating `blog-assets`,
  replaces `<slug>/images/` cleanly via
  [scripts/publish-assets.sh](scripts/publish-assets.sh), and creates or
  updates the Draft Post.
- Local builds without `IMAGE_BASE_URL` keep relative `src="images/<file>"`
  paths so `public/article.html` opens offline from `public/images/`.

### Blogger Theme Template

The Blogger Theme Template ([files/theme.xml](files/theme.xml)) is maintained
manually in this repository and uploaded through the Blogger web interface:

- **Minimal widgets:** Retains `Header1`, `Blog1`, `Profile1`,
  `BlogArchive1`, `BlogSearch1`, `Attribution1`, and `ReportAbuse1`.
- **Zero-latency system typography:** Drops all external Google Fonts in favour
  of a native `system-ui` sans-serif stack aligned with
  [files/article.css](files/article.css).
- **Mathematics ownership:** Plain Markdown Articles compile TeX equations to
  native HTML5 `<math>` at build time (`--math-method=mathml`), while R
  Markdown Articles retain per-Post MathJax in [files/make.R](files/make.R)
  without a global MathJax script in `files/theme.xml`.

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

See [Blogger API docs](https://developers.google.com/blogger/docs/3.0/using)
and [docs/refresh_token.md](docs/refresh_token.md) for setup instructions.

## Quality Checks and Offline Tests

The CI workflow ([ci.yml](.github/workflows/ci.yml)) runs automatically on
pushes and pull requests touching `config/`, `scripts/`, `files/article_md.mk`,
`files/make.R`, `files/theme.xml`, `test-rmd/`, `.github/workflows/`, or
`Makefile`. Run the same checks locally:

```bash
make check              # Bash syntax, ShellCheck, shfmt, Python/ruff,
                        # Runtime Policy drift check, and R lintr
make test               # Runs test-shell, test-python, and test-rmd-pipeline
make test-shell         # Offline Bash unit and integration tests
make test-theme         # Offline Blogger theme and MathML validation tests
make test-python        # Offline Python Build Plan and manifest tests
make test-rmd-pipeline  # Offline R Markdown Transform Pipeline unit tests
make test-rmd-roundtrip # End-to-end Rmd render to Post Payload check
```

Individual test suites can also be run directly:

```bash
bash scripts/tests/test-blogger-payload.sh
bash scripts/tests/test-blogger-plan.sh
bash scripts/tests/test-publish-assets.sh
bash scripts/tests/test-slug-reservation.sh
bash scripts/tests/test-theme-xml.sh
python3 -m unittest discover -s scripts/tests -p 'test_*.py' -v
Rscript scripts/tests/test-rmd-pipeline.R
bash scripts/tests/test-rmd-payload.sh  # requires rmarkdown and xml2
```

## Docker Images

Build and CI container images are pinned in the Runtime Policy
([config/runtimes.json](config/runtimes.json)) and verified against workflows by
`python3 scripts/publish_plan.py check-versions`:

### Pandoc (GHCR)

Used to build HTML Articles from Markdown:

```bash
docker pull ghcr.io/frankhjung/pandoc:3.11
```

### GNUR (GHCR)

Used to build HTML Articles from R Markdown and run R Markdown CI tests:

```bash
docker pull ghcr.io/frankhjung/gnur:4.6.2
```

## Mermaid Diagrams

Mermaid diagrams can be included in an Article (`files/*.mmd`) and rendered to
`images/*.png` via `make mermaid`.

### Install

Install
[mermaid-js/mermaid-cli](https://www.npmjs.com/package/@mermaid-js/mermaid-cli):

```bash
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
- `curl` and `jq` — HTTP client and JSON processing for
  `scripts/publish-blogger.sh`
- [ExifTool](https://exiftool.org/) and
  [ImageMagick](https://imagemagick.org/) — local image resizing and copyright
  EXIF tagging (`make image-resize`, `make image-annotate`)
- [GitHub Actions](https://github.com/features/actions) — workflow automation
- [GNU Make](https://www.gnu.org/software/make/) — build orchestration
- [Mermaid CLI](https://www.npmjs.com/package/@mermaid-js/mermaid-cli) — Mermaid
  diagram conversion (also requires `librsvg2-bin` for PDFs and Chrome)
- [Pandoc](https://pandoc.org/) — Markdown document conversion
- [Python 3](https://www.python.org/) with `PyYAML` — Build Plan resolution,
  manifest handling, and Runtime Policy checks (`scripts/publish_plan.py`)
- [R Markdown](https://rmarkdown.rstudio.com/) and
  [xml2](https://xml2.r-lib.org/) (`libxml2-dev`) — R document conversion and
  DOM transforms (`files/make.R`)
- [ShellCheck](https://www.shellcheck.net/) — Bash static analysis
  (`make check`)
- [TeX Live](https://tug.org/texlive/) (`xelatex` and `pdflatex`) — local PDF
  generation for Markdown and R Markdown Articles

## Archiving Articles

To retire completed Articles from `main` while preserving history and external
`blog-assets` images, run `make archive` from a clean `main` branch. Archiving
permanently reserves the Article Slug (`make new-article` and `publish.yml`
reject Slugs with existing `archive/<article>` or `archive/<article>-assets`
tags) via [scripts/slug-reservation.sh](scripts/slug-reservation.sh), and leaves
`<article>/images/` intact on `blog-assets` so Live Posts continue rendering
images cleanly:

```bash
make archive name=<article>
```

`make archive` checks that `HEAD` is on `main` with a clean working tree,
creates local archive reservation tags through
[scripts/slug-reservation.sh](scripts/slug-reservation.sh) (`archive/<article>`
on `main`, plus `archive/<article>-assets` when `<article>/` exists on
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

To list Articles in reverse date order:

```bash
# full path
find . -type f -name 'article.*md' -exec ls -lt {} +

# with just directory name
find * -type f -name 'article.*md' -printf '%TY-%Tm-%Td %TH:%TM %h\n' | sort -r
```

To restore an archived Article for read-only inspection later:

```bash
git checkout archive/article-2026
# You're in detached HEAD — browse freely, can't commit back
```
