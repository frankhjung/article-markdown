---
status: completed
---

# REQ-008 Simplify and Modernise Blogger Theme

The current Theme Template in [theme.xml](../files/theme.xml) (4,144 lines,
exported from Blogger's Essential `strm` Layouts v3 / Widget v2 theme) carries
unused widgets, orphaned AdSense markup and CSS, third-party Google Font
declarations, duplicated `<b:defaultmarkups>` and inline `<b:includable>`
blocks, and legacy styles that diverge from [article.css](../files/article.css).
Because [payload.sh](../scripts/blogger/payload.sh) strips `<style>` and
`<header id="title-block-header">` when extracting a Post Payload from a
Compiled Article, `theme.xml` is solely responsible for rendering Post
typography, tables, images, diagrams, mathematics, and code snippets on
[Frankly speaking ...](https://frankhjung.blogspot.com/).

See [GLOSSARY.md](GLOSSARY.md) for canonical repository terminology and the
official Blogger theme references:
[Widget Tags for Layouts](https://support.google.com/blogger/answer/46995),
[Page Elements Tags for Layouts](https://support.google.com/blogger/answer/46888),
and
[Customise CSS Tags for Layouts](https://support.google.com/blogger/answer/46871).

## Decision

Refactor [theme.xml](../files/theme.xml) into a clean, minimal, Layouts v3
compliant Theme Template tailored to long-form technical Articles, align local
Compiled Article styling in [article.css](../files/article.css) and plain
Markdown mathematics flags in [article_md.mk](../files/article_md.mk), and add
offline Theme Template verification to the repository test suite.

### 1. Blogger Layouts Compliance, Widgets, and Sidebar Invariants

- **Layouts v3 compliance:** Preserve valid XML (`b:layoutsVersion='3'`,
  `b:defaultwidgetversion='2'`, `b:responsive='true'`) conforming to Blogger's
  section, widget, data-tag, and `<b:skin>` variable specifications.
- **Retained widget inventory (7 widgets):** Retain only the widgets required
  for core reading, author profile, search, archives, and Blogger policy
  compliance:
  - `Header1` (`type='Header'` in `id='header'`) for blog title and subtitle.
  - `Blog1` (`type='Blog'` in `id='page_body'`) for the Post stream and
    single-item Post view.
  - `Profile1` (`type='Profile'` in `id='sidebar_bottom'`) for the author
    "About Me" profile widget.
  - `BlogArchive1` (`type='BlogArchive'` in `id='sidebar_bottom'`) for the
    hierarchical monthly archive list.
  - `BlogSearch1` (`type='BlogSearch'` in `id='search_top'`) for collapsible
    header search.
  - `Attribution1` (`type='Attribution'` in `id='footer'`) for copyright and
    Blogger attribution.
  - `ReportAbuse1` (`type='ReportAbuse'` in `id='footer'`) for Blogger Content
    Policy compliance on `blogspot.com`.
- **Removed widgets and sections (5 widgets, 2 sections):** Remove unused or
  redundant widgets and sections along with their `<b:skin>` variable `<Group>`
  blocks, CSS rules, and `<b:defaultmarkup>` entries:
  - `PageList1` and `<b:section id='page_list_top'>` (hidden, including its
    legacy `http://` URL setting and `.tabs` / `.overflow-popup` CSS).
  - `<b:section id='sidebar_top'>`, eliminating `.sidebar_top_wrapper` and the
    two-tier negative-margin HD sidebar CSS while relocating `Profile1` into
    `sidebar_bottom`.
  - `Label1` (hidden sidebar gadget; Post-level Labels in `Blog1` remain
    supported).
  - `Subscribe1` (hidden legacy Netvibes / My Yahoo feed dropdown and
    `.subscribe-popup` CSS).
  - `FeaturedPost1` (eliminating homepage duplication and `featuredPostIds`
    filtering inside `Blog1`).
  - `PopularPosts1` (eliminating multi-card clutter below single-item Posts).
- **Sidebar layout invariant:** Simplify `<aside class='sidebar-container'>` to
  a single `<b:section id='sidebar_bottom'>` hosting `Profile1` and
  `BlogArchive1`. Preserve Essential's responsive breakpoint (`sidebar.width +
  content.width + content.margin * 2`, i.e. `>= 1440px`): pinned left sidebar
  on wide screens (`>= 1440px`) and off-canvas hamburger drawer (`strm` JS)
  below `1440px`.
- **Orphaned AdSense, hero background, and includable cleanup:** Strip leftover
  `<b:defaultmarkup>` AdSense blocks, `maxNumAds` / `numDesktopAds` /
  `numMobileAds` / `hasVerticalAds` `<b:with>` wrappers, `inlineAd`
  includables, `.inline-ad` / `.vertical-ad-*` / `.adsbygoogle` CSS, and the
  unused 480px `.bg-photo-container` / `.bg-photo-overlay` blur layer. Prune
  redundant inline `<b:includable>` expansions where Layouts v3 / Widget v2
  defaults suffice, while keeping hooks required by
  `<b:template-script async='true' name='strm' version='1.0.0'/>`.

### 2. Zero-Latency System Typography and Heading Outline

- **Zero external web fonts:** Remove *all* Google Font `<Variable
  type="font">` declarations (`Damion`, `Playfair Display`, and `Roboto`) so
  `<b:include data='blog' name='all-head-content'/>` issues zero external
  Google Fonts stylesheet requests.
- **Unified system sans-serif stack:** Use a zero-latency system sans-serif
  stack (`system-ui, -apple-system, "Segoe UI", Roboto, "Helvetica Neue",
  Arial, sans-serif`) across *both* site UI/headings and `.post-body` body prose
  (`16px`–`17px`, `line-height: 1.65`) in both [theme.xml](../files/theme.xml)
  and [article.css](../files/article.css), replacing `Georgia` serif.
- **Monospace stack:** Use `"JetBrains Mono", "Fira Code", ui-monospace,
  "SFMono-Regular", Menlo, Monaco, Consolas, "Liberation Mono", monospace`, with
  both inline `code` and `<pre>` sized at `0.85em` (`line-height: 1.45`) for
  legibility alongside sans-serif prose.
- **Semantic heading hierarchy and scale:**
  - Remove the global `h3 { font-size: 16px }` override that currently renders
    `<h3>` smaller than body text.
  - Render `<h1 class="post-title">` on single-item Post views (and `<h2
    class="post-title">` on multi-item feed pages, adjusting the blog header
    heading tag appropriately on item pages) so Post sections (`h2`–`h6`)
    follow a valid, monotonic heading outline.
  - Define explicit typographic scale and spacing (`margin-top: 1.8em;
    margin-bottom: 0.75em; line-height: 1.3`) for `.post-body h2`–`h6`.

### 3. Colour Palette, Emphasis Invariants, and Contrast (WCAG AA)

Preserve the site's light canvas and `#1771ad` accent blue while lifting text
contrast to WCAG AA and softening heavy shadows. Reference Blogger skin
variables (`$(keycolor)`, `$(body.link.color)`) inside `theme.xml` CSS rules
instead of hardcoded hex literals so Blogger Theme Designer stays in sync.

| Token | Current | Accepted | Purpose |
| :--- | :--- | :--- | :--- |
| `body.background.color` | `#f4f4f4` | `#f6f8fa` | Page canvas |
| `posts.background.color` | `#ffffff` | `#ffffff` | Post card surface |
| `body.text.color` | `#5c5c5c` | `#24292f` | Primary prose (>12:1) |
| `blog.title.color` | `#757575` | `#374151` | Header title (WCAG AA) |
| `posts.byline.color` | `rgba(0,0,0,.54)` | `#57606a` | Dates and metadata |
| `keycolor` / links | `#1771ad` | `#1771ad` | Primary brand accent |
| `body.link.hover.color` | `#125a8a` | `#125a8a` | Link hover state |
| `.post-body em, i` | `#3b556e` | `#3b556e` | Muted italic emphasis |
| `posts.boxshadow.color` | `rgba(60,64,67,.30)` | `rgba(0,0,0,.05)` | Diffused card shadow |

Additional surface and emphasis invariants:

- **Post headings (`h2`–`h6`):** Style in accent blue (`$(keycolor)` in
  `theme.xml`; `var(--accent)` in `article.css`).
- **Bold emphasis (`b`, `strong`):** Keep natural dark prose colour (`#24292f`
  / `var(--text)`), updating [article.css](../files/article.css) so bold prose
  no longer uses `--accent` (`#1771ad`) and cannot be mistaken for links.
- **Italic emphasis (`em`, `i`):** Use `#3b556e`, resetting to `color: inherit`
  inside links (`a em, a i`), code blocks, and mathematics containers.
- **Card and sticky header polish:** Add `border: 1px solid #e5e7eb` and
  `border-radius: 8px` to `.post-outer-container`, and soften `.sticky` header
  shadow from `0 0 20px 0 rgba(0,0,0,.7)` to `0 1px 6px rgba(0,0,0,.08)` with
  a `1px solid #e5e7eb` bottom border.

### 4. Technical Content Ownership (Tables, Media, Mathematics, Code)

- **Tables:**
  - Support horizontal overflow scrolling on narrow viewports (`display: block;
    overflow-x: auto; max-width: 100%; -webkit-overflow-scrolling: touch`) so
    wide tables never overflow `.post-outer-container`.
  - Replace percentage padding (`1% 1.5%`) with fixed `0.6em 0.9em` cell
    padding, add `font-variant-numeric: tabular-nums` and `word-break: normal`,
    style header cells with `$(keycolor)`, use `#d8dee4` borders, and add
    subtle `#f8fafc` even-row striping.
- **Images, banners, and diagrams:**
  - Centre standalone images and generated R or Mermaid diagrams (`display:
    block; max-width: 100%; height: auto; margin: 1.25em auto; border-radius:
    4px`) and style `<figure>` / `<figcaption>` captions consistently.
- **Mathematics split-ownership contract (no MathJax v2/v3 collision):**
  - *Plain Markdown (`.md`):* Pass `--math-method=mathml` explicitly in
    [article_md.mk](../files/article_md.mk) (`pandoc --from=gfm --to=html5
    --math-method=mathml ...`) so Pandoc emits native HTML5 `<math>` elements
    at build time with zero client-side JavaScript and no deprecation warnings
    on Pandoc 3.11+.
  - *R Markdown (`.Rmd`):* Retain per-Post MathJax in [make.R](../files/make.R),
    leaving [payload.sh](../scripts/blogger/payload.sh) and
    [test-rmd-payload.sh](../scripts/tests/test-rmd-payload.sh) invariants
    unchanged.
  - *Theme Template (`theme.xml`):* Do **not** load global MathJax v3 in
    `<head>`, preventing `window.MathJax` collisions with existing and future
    `.Rmd` Posts that load MathJax v2. Add display-equation scroll containment
    for both native MathML and MathJax, and exempt math descendants from
    `.post-body em, .post-body i` colour overrides:

```css
.post-body mjx-container[display="true"],
.post-body .MathJax_Display,
.post-body math[display="block"] {
  display: block;
  overflow-x: auto;
  overflow-y: hidden;
  max-width: 100%;
  padding: 0.25em 0;
}
```

- **Code snippets and blockquotes:**
  - Keep the GitHub-inspired light Pandoc syntax-highlighting palette and
    `3px solid $(keycolor)` left accent on `<pre>`, replacing hardcoded
    `#1771ad` with `$(keycolor)`.
  - Enforce `word-break: normal; overflow-wrap: normal` on `.post-body pre`,
    `.post-body code`, and `.post-body table` so Essential's global
    `word-break: break-word` does not split identifiers mid-token.
  - Replace Essential's `font-size: x-large; text-align: center` magazine
    pull-quote `blockquote` rule with a left-bordered technical callout
    (`border-left: 4px solid $(keycolor); padding: 0.75em 1.2em; margin: 1.25em
    0; background: #f8fafc; text-align: left; font-size: 1em; font-style:
    italic; color: #3b556e`).

### 5. Data Ownership, CI Verification, and Non-Goals

- **Manual Theme Template boundary:** [theme.xml](../files/theme.xml) remains
  manually authored and manually uploaded via the Blogger web UI.
  [article.css](../files/article.css) remains an independent stylesheet using
  standard CSS custom properties (`--accent`, `--text`, etc.) for local
  Compiled Article previews, propagated via `make update-links`.
- **Automated CI verification (`make check` / `make test`):** Add an offline
  Theme Template validation test (`scripts/tests/test-theme-xml.sh`, wired
  into `SHELL_TESTS` for `make check` and `make test`) that fails closed
  unless:
  1. [theme.xml](../files/theme.xml) is well-formed XML (`xmllint --noout` or
     Python `xml.etree.ElementTree` fallback).
  2. Every `$(variable.name)` skin token referenced in CSS resolves to a
     declared `<Variable name="..."/>`.
  3. Zero external Google Font `<Variable type="font">` declarations remain.
  4. Only the seven approved `<b:widget>` IDs (`Header1`, `Blog1`, `Profile1`,
     `BlogArchive1`, `BlogSearch1`, `Attribution1`, `ReportAbuse1`) exist, and
     zero AdSense widgets or scripts remain.
- **Markdown MathML verification:** Verify
  [article_md.mk](../files/article_md.mk) passes `--math-method=mathml` and
  renders `$...$` / `$$...$$` to `<math>` elements without deprecation
  warnings.
- **Visual verification:** Check Blogger Theme Preview and Draft Post previews
  using [test-md/article.md](../test-md/article.md) and
  [test-rmd/article.Rmd](../test-rmd/article.Rmd) across headings, blockquotes,
  wide tables, images/diagrams, inline and display mathematics, and code blocks
  on desktop (`>= 1440px`), tablet/mobile (`<= 800px`), and print (`@media
  print`).
- **Non-goals:**
  - Automating Blogger theme uploads via REST API or custom scripts.
  - Auto-generating [theme.xml](../files/theme.xml) from
    [article.css](../files/article.css) during `make`.
  - Adding a dark-mode toggle or replacing Blogger's `strm` runtime script.
  - Altering [payload.sh](../scripts/blogger/payload.sh) or R Markdown MathJax
    behaviour.

## Consequences

- Shrinks [theme.xml](../files/theme.xml) by roughly 45–50% (from 4,144 lines
  to ~2,300 lines) by removing five unused widgets, two sections, AdSense
  remnants, and duplicated includables.
- Eliminates all external Google Font requests (`Damion`, `Playfair Display`,
  and `Roboto`), delivering zero-latency system sans-serif typography with WCAG
  AA contrast across headers, prose, and metadata.
- Prevents MathJax v2/v3 collisions by pairing native build-time MathML for
  `.md` Articles with existing per-Post MathJax for `.Rmd` Articles, while
  backing Theme Template invariants with automated offline CI checks.

## Completion Note

Refactored [theme.xml](../files/theme.xml) from 4,144 lines to 2,325 lines with
the seven approved widgets (including `Profile1` in `sidebar_bottom`), zero
external Google Fonts, WCAG AA contrast tokens, single-item `<h1>` Post
headings, and aligned technical content styling. Updated
[article.css](../files/article.css) and [article_md.mk](../files/article_md.mk)
(propagated via `make update-links`), added
[test-theme-xml.sh](../scripts/tests/test-theme-xml.sh), updated
[ci.yml](../.github/workflows/ci.yml), and updated [README.md](../README.md)
and [GLOSSARY.md](GLOSSARY.md). Verified with `make check` and `make test`.
