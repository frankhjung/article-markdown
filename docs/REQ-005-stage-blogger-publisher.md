---
status: completed
---

# REQ-005 Stage Blogger Publisher into Pure and Effectful Modules

The current publisher implementation in
[publish-blogger.sh](../scripts/publish-blogger.sh) combines payload extraction,
validation, OAuth exchange, remote state scanning, conflict decisions, and
POST/PATCH writes in one large script. This increases fan-in at a single
module, makes correctness harder to reason about, and limits focused testing of
domain rules without network side effects.

## Decision

Refactor [publish-blogger.sh](../scripts/publish-blogger.sh) into a thin,
backwards-compatible CLI facade backed by explicit pure and effectful stages.

### Module Layout and Boundaries

Split the publisher implementation into three sourced Bash modules under
`scripts/blogger/`:

1. **`scripts/blogger/payload.sh` (Pure payload stage):** Extracts Post Payload
   HTML from a Compiled Article, validates Post Payload size and allowed tag
   `src` schemes, and builds the JSON request body. Must have zero network,
   OAuth, or `curl` dependencies.
2. **`scripts/blogger/plan.sh` (Pure planning stage):** Evaluates exact-title
   Post matches against the repository's draft-only invariants and produces a
   deterministic Publish Plan. Must have zero network, OAuth, or `curl`
   dependencies.
3. **`scripts/blogger/client.sh` (Effectful execution stage):** Owns OAuth 2.0
   token exchange, paginated Blogger Post scanning, bounded HTTP retries, and
   Draft Post `POST`/`PATCH` execution.

### Publish Plan Contract

`scripts/blogger/client.sh` scans Blogger for exact-title matches and passes
structured JSON match records (`[{"id": "<id>", "status": "<status>"}]`) into
`scripts/blogger/plan.sh`.

`scripts/blogger/plan.sh` always returns data (exit status `0`) on stdout as a
structured JSON Publish Plan object:

```json
{
  "action": "create | update | abort",
  "title": "<exact title>",
  "post_id": "<id or null>",
  "reason": "<human-readable explanation>",
  "matches": [
    {"id": "<id>", "status": "<status>"}
  ]
}
```

Planning invariants:

- Any non-`DRAFT` match (`LIVE`, `SCHEDULED`, or an unexpected status) produces
  `action: "abort"`.
- Multiple (`> 1`) `DRAFT` matches produce `action: "abort"`.
- A single `DRAFT` match produces `action: "update"` with `post_id` set to the
  matching Draft Post identifier.
- Zero matches produce `action: "create"` with `post_id: null`.

The CLI facade ([publish-blogger.sh](../scripts/publish-blogger.sh)) and
execution stage (`scripts/blogger/client.sh`) inspect `.action` and exit
non-zero on `"abort"`, printing `.reason` to stderr.

### Preflight, Retries, and Concurrency

- `--preflight` and the publish write step continue to scan Blogger
  independently (no persisted Publish Plan file handoff across CI steps),
  preventing time-of-check to time-of-use staleness while updating
  `blog-assets`.
- When a `POST` write fails with HTTP 5xx or a transport error,
  `scripts/blogger/client.sh` rescans Blogger by exact title and routes the
  rescanned matches back through `scripts/blogger/plan.sh`:
  - `abort`: halt immediately with a non-zero exit rather than mutating a
    conflicting Post.
  - `update`: switch subsequent retry attempts to `PATCH` using the discovered
    `post_id`.
  - `create`: retry `POST ?isDraft=true` up to the bounded retry limit.
- Successful 2xx writes continue to verify `.status == "DRAFT"` in the Blogger
  response.

### Verification and Non-Goals

- Add deterministic offline unit tests for `scripts/blogger/payload.sh` and
  `scripts/blogger/plan.sh` under `scripts/tests/`.
- Preserve full backwards compatibility for
  [publish-blogger.sh](../scripts/publish-blogger.sh) CLI flags, environment
  variables, exit codes, and [publish.yml](../.github/workflows/publish.yml)
  invocations.
- **Explicit non-goals** (deferred to
  [REQ-008](REQ-008-publisher-hardening-backlog.md)): replacing shell-based
  HTML extraction with a structured parser, removing or changing credential CLI
  flags, altering Blogger API v3 behaviour, and adding full mock HTTP/OAuth
  integration tests for `scripts/blogger/client.sh`.

## Consequences

- Establishes a stable, testable Publish Plan contract between pure domain rules
  and Blogger network mutations.
- Enables deterministic offline unit testing of Post Payload extraction,
  validation, and conflict invariants without network mocks.
- Contains OAuth credentials, retries, and Blogger HTTP mutations inside
  `scripts/blogger/client.sh` while keeping existing CLI and CI contracts
  unchanged.

## Completion Note

Implemented by splitting publisher responsibilities into:

- `scripts/blogger/payload.sh` (pure payload stage),
- `scripts/blogger/plan.sh` (pure planning stage), and
- `scripts/blogger/client.sh` (effectful execution stage),

with `scripts/publish-blogger.sh` retained as a thin, backwards-compatible CLI
facade. Added fail-closed planning/validation guards (non-array JSON, missing
Draft `id`, and empty `src` attributes), bounded `curl` timeouts, deterministic
offline unit tests under `scripts/tests/`, and automated script checks via
`make check`, `make test`, and [ci.yml](../.github/workflows/ci.yml), while
preserving existing [publish.yml](../.github/workflows/publish.yml) invocation
and draft-only publishing behaviour.
