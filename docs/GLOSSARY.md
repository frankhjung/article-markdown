# Glossary

## Archive

A read-only historical snapshot of a completed Article recorded via Git tags
before removing the Article's source directory from the main branch. Archiving
permanently reserves the Article's folder name and preserves both the Article
source and any externally hosted images so Live Posts continue to render without
broken media.

## Article

A self-contained source folder in the repository, uniquely named by its folder
slug across active and archived history, containing a single Markdown or R
Markdown manuscript, build rules, local images, and optional supporting data.
Not the same as a Post, which is the remote entry hosted on Blogger.

## Asset Branch

The dedicated orphan Git branch (`blog-assets`) that stores and serves external
image files over public HTTPS for R Markdown Posts. Unlike the main branch, the
Asset Branch retains an Article's images permanently even after the Article is
archived.

## Build Artefact

The immutable output bundle produced by a workflow build job and consumed by the
downstream publish job, containing `article.html`, `manifest.json`, and
optional staged `images/*` files. Publishing derives target `Slug`, `title`,
`Labels`, and image presence solely from the verified Build Artefact rather than
ad-hoc cross-job flags.

_Avoid_: build output, job artefact

## Build Plan

The deterministic pre-build decision (`skip` or `build`) resolved from workflow
dispatch inputs and Article front matter before any container build runs. A
Build Plan records the validated `Slug`, Article type (`md` or `rmd`), resolved
title, `Labels`, and authoritative `Runtime Policy` image. Distinct from the
downstream Publish Plan.

_Avoid_: publish plan, build spec

## Compiled Article

The standalone HTML document generated locally or in continuous integration from
an Article's source manuscript, styled for offline browser preview. Not the same
as a Post Payload, which strips local page styling and title headers before
upload to Blogger.

_Avoid_: post HTML, payload

## Draft Post

A Post stored privately on Blogger (`DRAFT` status) for author review and manual
publication. Automated publishing creates or updates only Draft Posts and never
transitions a Post to Live Post or Scheduled Post status.

## Effectful Stage

A publisher or rendering stage allowed to perform side effects such as OAuth
token exchange, Blogger API reads and writes, `rmarkdown` rendering, image
staging, Asset Branch Git pushes, and staged output commits to `public/`. In
this repository, effectful stages live in `scripts/blogger/client.sh`,
`scripts/publish-assets.sh`, and the render, stage, and commit steps of
`files/make.R`.

## Labels

The classification categories attached to a Post on Blogger. By default, Labels
are derived verbatim from an Article's front-matter Tags, unless explicitly
overridden when triggering a publish run.

## Live Post

A Post publicly visible to readers on Blogger (`LIVE` status). Automated
publishing treats any existing Live Post with the same title as immutable and
aborts rather than overwriting it.

_Avoid_: published post

## Post

A blog entry resource hosted on Google Blogger, identified in the publishing
workflow by its exact case-sensitive title and lifecycle status (`DRAFT`,
`LIVE`, or `SCHEDULED`).

## Post Payload

The extracted HTML fragment transmitted to Blogger as a Post body, consisting of
the Compiled Article's inner body content (without duplicate title, author, or
date headers, and without embedded theme stylesheets) plus any required external
HTTPS script elements.

_Avoid_: article HTML

## Publish Plan

The deterministic decision (`create`, `update`, or `abort`) derived from
comparing a target Article title against existing Blogger Posts before any
remote write occurs. A Publish Plan captures the chosen action, the target Draft
Post identifier when updating, and the conflicting matches and reason when
aborting. Distinct from the upstream Build Plan.

_Avoid_: write action, diff

## Publisher Facade

The thin CLI entrypoint (`scripts/publish-blogger.sh`) that parses flags,
orchestrates staged modules, and preserves backwards-compatible workflow and
environment contracts without owning Blogger domain rules directly.

## Pure Stage

A module or pipeline stage that must not perform network, OAuth, `curl`, or
external render side effects. Pure stages in this repository are
`scripts/publish_plan.py`, `scripts/blogger/payload.sh`,
`scripts/blogger/plan.sh`, and the in-memory `xml2` DOM transform and Validation
Gate stages in `files/make.R`.

## Runtime Policy

The single authoritative declaration (`config/runtimes.json`) of container
images and pinned tags used across build and continuous integration workflows.
Workflow YAML files must match the declared Runtime Policy without unmanaged
images or drifted tags.

_Avoid_: image list, pinned versions

## Scheduled Post

A Post queued on Blogger (`SCHEDULED` status) for automatic publication at a
future timestamp. Automated publishing treats any Scheduled Post with the same
title as immutable and aborts rather than overwriting it.

## Slug

The unique, permanent lowercase kebab-case folder identifier of an Article
across active and archived history. Once an Article is archived, its Slug is
permanently reserved so neither new Articles nor subsequent publications can
reuse it, and Slugs ending with `-assets` are disallowed to avoid colliding
with archived asset references.

_Avoid_: article name, folder path

## Tags

The list of topical keywords declared in an Article's YAML front matter
(`tags:`). Tags serve as the canonical source metadata in the repository from
which Blogger Labels are populated.

_Avoid_: front-matter labels

## Theme Template

The version-controlled Blogger XML layout and skin stylesheet
(`files/theme.xml`) uploaded manually through the Blogger web interface to
govern site-wide page elements, navigation widgets, typography, and Post Payload
presentation. Distinct from `files/article.css`, which styles local Compiled
Article HTML previews offline.

_Avoid_: Blogger CSS, site stylesheet

## Transform Pipeline

The ordered sequence of explicit stages in `files/make.R` that compiles an R
Markdown Article into a validated Compiled Article and staged image assets:
controlled HTML rendering, image staging, `xml2` DOM normalisation and
image-source rewriting, final Validation Gate checks, and commit to `public/`.
Distinct from the downstream Blogger publishing workflow.

_Avoid_: post-processing script, render hack

## Validation Gate

The single fail-closed invariant check executed once on the final normalised
HTML DOM and staged image set before committing a Compiled Article to
`public/`. It verifies `title-block-header` structure, absence of
`header-attrs.js`, rewritten local image `src` paths, and staged file presence.
Publish-time script and URL scheme validation remains owned by
`scripts/blogger/payload.sh`.

_Avoid_: smoke check, partial check
