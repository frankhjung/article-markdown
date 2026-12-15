#!/usr/bin/env bash
# Integration tests for scripts/slug-reservation.sh using temporary Git repos.
#
# Exercises slug format validation, local and origin tag collision checks
# (including -assets tags), read-only check output, offline degradation, and
# archive tag creation via record.

set -Eeuo pipefail
shopt -s inherit_errexit
IFS=$'\n\t'

SCRIPT_DIR="$(CDPATH="" cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT="$(CDPATH="" cd -- "${SCRIPT_DIR}/../.." && pwd -P)"
SLUG_SCRIPT="${REPO_ROOT}/scripts/slug-reservation.sh"
TMP_DIR="$(mktemp -d)"

# Remove temporary Git repositories on exit or signal.
cleanup() {
  rm -rf "${TMP_DIR}"
}
trap cleanup EXIT INT TERM

# Abort the test run with a failure message on stderr.
fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

# Report a completed test group on stdout.
pass() {
  printf 'PASS: %s\n' "$1"
}

# Assert that a command exits with zero status.
expect_success() {
  if ! "$@"; then
    fail "expected success: $*"
  fi
}

# Assert that a command exits with non-zero status.
expect_failure() {
  if "$@"; then
    fail "expected failure: $*"
  fi
}

# Assert that haystack contains the literal needle substring.
assert_contains() {
  local -r haystack="$1"
  local -r needle="$2"
  if [[ "${haystack}" != *"${needle}"* ]]; then
    fail "expected output to contain '${needle}', got: ${haystack}"
  fi
}

# Assert that haystack does not contain the literal needle substring.
assert_not_contains() {
  local -r haystack="$1"
  local -r needle="$2"
  if [[ "${haystack}" == *"${needle}"* ]]; then
    fail "expected output not to contain '${needle}', got: ${haystack}"
  fi
}

# Create a temporary bare origin repository and seeded local clone on main.
setup_repo() {
  local -r origin="${TMP_DIR}/origin.git"
  local -r work="${TMP_DIR}/work"

  git init --bare "${origin}" >/dev/null
  git clone "${origin}" "${work}" >/dev/null 2>&1
  git -C "${work}" config user.name "Test User"
  git -C "${work}" config user.email "test@example.com"
  printf 'seed\n' >"${work}/README.md"
  git -C "${work}" add README.md
  git -C "${work}" commit -m "seed" >/dev/null
  git -C "${work}" branch -M main
  git -C "${work}" push -u origin main >/dev/null 2>&1
}

# Verify slug regex enforcement, -assets suffix rejection, and flag guards.
test_slug_validation() {
  local -r work="${TMP_DIR}/work"
  expect_failure bash "${SLUG_SCRIPT}" assert --repo "${work}" "Bad_Slug"
  expect_failure bash "${SLUG_SCRIPT}" assert --repo "${work}" "good-assets"
  expect_failure bash "${SLUG_SCRIPT}" assert --repo "${TMP_DIR}" "Bad_Slug"
  expect_failure bash "${SLUG_SCRIPT}" record --allow-offline \
    --repo "${work}" "good-slug-1"
  expect_success bash "${SLUG_SCRIPT}" assert --repo "${work}" "good-slug-1"
  pass "slug validation"
}

# Verify assert rejects local and remote archive/<slug> and -assets tags.
test_local_and_remote_reservations() {
  local -r work="${TMP_DIR}/work"

  git -C "${work}" tag -a archive/local-hit -m "local"
  expect_failure bash "${SLUG_SCRIPT}" assert --repo "${work}" "local-hit"

  git -C "${work}" tag -a archive/local-asset-only-assets -m "local assets"
  expect_failure bash "${SLUG_SCRIPT}" assert --repo "${work}" \
    "local-asset-only"

  git -C "${work}" tag -a archive/remote-hit -m "remote"
  git -C "${work}" push origin refs/tags/archive/remote-hit >/dev/null
  git -C "${work}" tag -d archive/remote-hit >/dev/null
  expect_failure bash "${SLUG_SCRIPT}" assert --repo "${work}" "remote-hit"

  git -C "${work}" tag -a archive/remote-asset-only-assets -m "remote assets"
  git -C "${work}" push origin refs/tags/archive/remote-asset-only-assets \
    >/dev/null
  git -C "${work}" tag -d archive/remote-asset-only-assets >/dev/null
  expect_failure bash "${SLUG_SCRIPT}" assert --repo "${work}" \
    "remote-asset-only"

  pass "local and remote reservation checks"
}

# Verify read-only check output for unreserved, local, remote, and offline.
test_check_reporting() {
  local -r work="${TMP_DIR}/work"
  local output

  output="$(bash "${SLUG_SCRIPT}" check --repo "${work}" "free-slug")"
  assert_contains "${output}" "slug=free-slug"
  assert_contains "${output}" "local_reserved=false"
  assert_contains "${output}" "remote_state=reachable"
  assert_contains "${output}" "remote_reserved=false"

  output="$(bash "${SLUG_SCRIPT}" check --repo "${work}" "local-hit")"
  assert_contains "${output}" "local_reserved=true"
  assert_contains "${output}" "local_ref=refs/tags/archive/local-hit"
  assert_contains "${output}" "remote_reserved=false"

  output="$(bash "${SLUG_SCRIPT}" check --repo "${work}" "remote-hit")"
  assert_contains "${output}" "local_reserved=false"
  assert_contains "${output}" "remote_state=reachable"
  assert_contains "${output}" "remote_reserved=true"
  assert_contains "${output}" "refs/tags/archive/remote-hit"

  git -C "${work}" remote set-url origin "${TMP_DIR}/missing-remote.git"
  expect_failure bash "${SLUG_SCRIPT}" check --repo "${work}" "free-slug"
  output="$(
    bash "${SLUG_SCRIPT}" check --allow-offline --repo "${work}" "free-slug"
  )"
  assert_contains "${output}" "local_reserved=false"
  assert_contains "${output}" "remote_state=unreachable"
  assert_not_contains "${output}" "remote_reserved="
  git -C "${work}" remote set-url origin "${TMP_DIR}/origin.git"

  pass "check subcommand reporting"
}

# Verify fail-closed remote checks and --allow-offline local enforcement.
test_offline_behavior() {
  local -r work="${TMP_DIR}/work"
  git -C "${work}" remote set-url origin "${TMP_DIR}/missing-remote.git"
  expect_failure bash "${SLUG_SCRIPT}" assert --repo "${work}" "offline-slug"
  expect_success bash "${SLUG_SCRIPT}" assert --allow-offline --repo "${work}" \
    "offline-slug"
  expect_failure bash "${SLUG_SCRIPT}" assert --allow-offline --repo "${work}" \
    "local-hit"
  git -C "${work}" remote set-url origin "${TMP_DIR}/origin.git"
  pass "offline behavior"
}

# Verify record creates archive/<slug> and conditional archive/<slug>-assets.
test_record_without_and_with_assets() {
  local -r work="${TMP_DIR}/work"
  local output

  output="$(bash "${SLUG_SCRIPT}" record --repo "${work}" "without-media")"
  assert_contains "${output}" "refs/tags/archive/without-media"
  assert_not_contains "${output}" "refs/tags/archive/without-media-assets"
  git -C "${work}" show-ref --verify --quiet \
    "refs/tags/archive/without-media" ||
    fail "missing archive/without-media tag"

  git -C "${work}" checkout --orphan blog-assets >/dev/null 2>&1
  git -C "${work}" rm -rf . >/dev/null 2>&1 || true
  mkdir -p "${work}/with-media/images"
  printf 'x\n' >"${work}/with-media/images/a.txt"
  git -C "${work}" add with-media/images/a.txt
  git -C "${work}" commit -m "assets" >/dev/null
  git -C "${work}" push origin blog-assets >/dev/null
  git -C "${work}" checkout main >/dev/null 2>&1

  output="$(bash "${SLUG_SCRIPT}" record --repo "${work}" "with-media")"
  assert_contains "${output}" "refs/tags/archive/with-media"
  assert_contains "${output}" "refs/tags/archive/with-media-assets"
  git -C "${work}" show-ref --verify --quiet \
    "refs/tags/archive/with-media-assets" ||
    fail "missing archive/with-media-assets tag"

  pass "record command creates expected tags"
}

# Run all integration test suites sequentially.
main() {
  setup_repo
  test_slug_validation
  test_local_and_remote_reservations
  test_check_reporting
  test_offline_behavior
  test_record_without_and_with_assets
  printf 'All slug reservation tests passed.\n'
}

main "$@"
