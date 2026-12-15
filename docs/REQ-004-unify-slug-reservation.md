---
status: completed
---

# REQ-004 Unify archived slug and asset reservation

The current slug-reservation rules are duplicated across
[Makefile](../Makefile) (`new-article` and `archive`) and
[publish.yml](../.github/workflows/publish.yml) (`publish` job pre-checks),
with slightly different execution order and failure behaviour. We should define
one canonical slug-reservation module that enforces the same checks for
`archive/<name>` and `archive/<name>-assets` before article creation,
publication, and archival mutation, so the invariant is enforced once and
called everywhere.

## Decision

Create a single reservation module at
[slug-reservation.sh](../scripts/slug-reservation.sh) that owns Slug validation,
local and remote reservation checks, and local archive tag lifecycle. All
callers must use this CLI rather than reimplementing tag checks.

### Implementation Surface and Interface

Implement `scripts/slug-reservation.sh` as a standalone Bash CLI using
`set -Eeuo pipefail` (matching
[publish-blogger.sh](../scripts/publish-blogger.sh)) with the following
subcommands and flags:

1. `check <slug>`: Inspect local and `origin` reservation tags
   (`archive/<slug>` and `archive/<slug>-assets`) in read-only mode, reporting
   reservation status and any matching refs.
2. `assert <slug>`: Enforce precondition checks and exit non-zero if the Slug
   is invalid, reserved locally or on `origin`, or if `origin` cannot be
   queried (unless `--allow-offline` is set).
3. `record <slug>`: Execute the local tag-lifecycle step for archiving —
   assert availability (fail-closed), inspect `origin/blog-assets` for
   `<slug>/`, create annotated local tags `archive/<slug>` at `HEAD` and
   `archive/<slug>-assets` at `FETCH_HEAD` (when assets exist), and output the
   created tag refs for the caller to push.

Supported options:

- `--repo <dir>`: Target a specific Git working directory (such as `repo/` in
  CI workflows).
- `--allow-offline`: Opt-in flag for `check` and `assert` that warns and
  continues when `origin` is unreachable, while still enforcing local tag
  checks.

### Slug Invariants

Every subcommand must validate `<slug>` before touching Git state:

- `<slug>` must be a single-segment lowercase kebab-case identifier matching
  `^[a-z0-9]+(-[a-z0-9]+)*$`.
- Slugs ending in `-assets` are forbidden so an Article's source tag
  (`archive/<slug>`) can never collide with another Article's asset tag
  (`archive/<slug>-assets`).

### Failure Modes and Offline Degradation

- Remote queries fail closed by default whenever `origin` is unreachable or
  `git ls-remote` fails.
- Only `make new-article` passes `--allow-offline` so authors can scaffold new
  drafts offline with a warning while local tag checks remain enforced.
- `make archive` and [publish.yml](../.github/workflows/publish.yml) always run
  fail-closed.

### Caller Integration, Ordering, and Atomicity

- **`Makefile` (`new-article`)**: Run
  `scripts/slug-reservation.sh assert --allow-offline <slug>` before creating
  directories or switching branches.
- **`Makefile` (`archive`)**: Run `scripts/slug-reservation.sh record <slug>`
  to create the local reservation tags, then perform `git rm -r <slug>`,
  `git commit`, and a single atomic push
  (`git push --atomic origin main <created-tags>`) so `main` is never updated
  without its archive tags.
- **`publish.yml`**: Run `scripts/slug-reservation.sh assert --repo ... <slug>`
  in both `detect` (fail-fast before Docker builds) and `publish` (authoritative
  pre-mutation guard inside the `publish-blog-assets` concurrency group to
  prevent time-of-check to time-of-use races with `make archive`).

### Non-Goals

The reservation module does not modify working-tree files, execute `git rm` or
`git commit`, push refs to `origin`, or delete and reclaim existing archive
tags.

## Consequences

- Enforces a single source of truth for Slug syntax and reservation invariants.
- Keeps failure messaging and exit conditions consistent across local and CI
  entry points.
- Fails fast in CI before expensive Docker builds while preserving an
  authoritative guard before Blogger and asset-branch mutations.
- Prevents split-brain archive pushes via atomic `main` and tag updates, while
  preserving offline drafting for `make new-article`.
