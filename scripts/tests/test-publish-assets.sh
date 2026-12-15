#!/usr/bin/env bash
# Integration tests for scripts/publish-assets.sh using temporary Git repos.
#
# Exercises orphan blog-assets bootstrap, unchanged-image idempotency, isolated
# per-article directory replacement, and fail-closed guards for missing/empty
# images, invalid slugs, unreachable remotes, and non-fast-forward conflicts.

set -Eeuo pipefail
shopt -s inherit_errexit
IFS=$'\n\t'

SCRIPT_DIR="$(CDPATH="" cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT="$(CDPATH="" cd -- "${SCRIPT_DIR}/../.." && pwd -P)"
ASSET_SCRIPT="${REPO_ROOT}/scripts/publish-assets.sh"
TMP_DIR="$(mktemp -d)"

# Remove temporary directories and repositories on exit or signal.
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

# Assert that a command exits zero while capturing diagnostics on failure.
expect_success() {
  local output=""
  if ! output="$("$@" 2>&1)"; then
    printf '%s\n' "${output}" >&2
    fail "expected success: $*"
  fi
}

# Assert that a command exits non-zero and output contains expected text.
expect_failure_containing() {
  local -r expected="$1"
  shift
  local output=""
  if output="$("$@" 2>&1)"; then
    printf '%s\n' "${output}" >&2
    fail "expected failure: $*"
  fi
  assert_contains "${output}" "${expected}"
}

# Assert that haystack contains the literal needle substring.
assert_contains() {
  local -r haystack="$1"
  local -r needle="$2"
  if [[ "${haystack}" != *"${needle}"* ]]; then
    fail "expected output to contain '${needle}', got: ${haystack}"
  fi
}

# Seed a bare origin repository and shallow working clone on main.
setup_repos() {
  local -r origin="${TMP_DIR}/origin.git"
  local -r work="${TMP_DIR}/work"

  git init --bare "${origin}" >/dev/null
  git clone "${origin}" "${work}" >/dev/null 2>&1
  git -C "${work}" config user.name "Seed User"
  git -C "${work}" config user.email "seed@example.com"
  printf 'seed\n' >"${work}/README.md"
  git -C "${work}" add README.md
  git -C "${work}" commit -m "seed main" >/dev/null
  git -C "${work}" branch -M main
  git -C "${work}" push -u origin main >/dev/null 2>&1
}

# Verify orphan blog-assets bootstrap and unchanged-run idempotency.
test_bootstrap_and_idempotency() {
  local -r origin="${TMP_DIR}/origin.git"
  local -r work="${TMP_DIR}/work"
  local -r img_dir="${TMP_DIR}/imgs-alpha"
  local out
  local count_before
  local count_after

  mkdir -p "${img_dir}"
  printf 'img-1' >"${img_dir}/fig1.png"
  printf 'img-2' >"${img_dir}/fig2.jpg"

  expect_success bash "${ASSET_SCRIPT}" \
    --repo "${work}" --article "alpha-post" --images-dir "${img_dir}"

  if ! git --git-dir="${origin}" show-ref --verify --quiet \
    refs/heads/blog-assets; then
    fail "expected blog-assets branch to exist on origin"
  fi

  count_before="$(git --git-dir="${origin}" rev-list --count blog-assets)"
  if [[ "${count_before}" != "1" ]]; then
    fail "expected 1 commit on blog-assets after bootstrap, got ${count_before}"
  fi

  out="$(
    bash "${ASSET_SCRIPT}" \
      --repo "${work}" --article "alpha-post" --images-dir "${img_dir}" 2>&1
  )"
  assert_contains "${out}" "No asset changes for alpha-post"

  count_after="$(git --git-dir="${origin}" rev-list --count blog-assets)"
  if [[ "${count_after}" != "1" ]]; then
    fail "expected unchanged re-run to create no commit, got ${count_after}"
  fi
  pass "orphan bootstrap and idempotency"
}

# Verify updating one article leaves other articles intact and removes stale files.
test_update_isolation() {
  local -r origin="${TMP_DIR}/origin.git"
  local -r work="${TMP_DIR}/work"
  local -r img_alpha="${TMP_DIR}/imgs-alpha-v2"
  local -r img_beta="${TMP_DIR}/imgs-beta"
  local -r inspect="${TMP_DIR}/inspect"

  mkdir -p "${img_beta}"
  printf 'beta-1' >"${img_beta}/beta.png"
  expect_success bash "${ASSET_SCRIPT}" \
    --repo "${work}" --article "beta-post" --images-dir "${img_beta}"

  mkdir -p "${img_alpha}"
  printf 'img-1-updated' >"${img_alpha}/fig1.png"
  printf 'img-3' >"${img_alpha}/fig3.png"
  expect_success bash "${ASSET_SCRIPT}" \
    --repo "${work}" --article "alpha-post" --images-dir "${img_alpha}"

  git clone --branch blog-assets --single-branch "${origin}" "${inspect}" \
    >/dev/null 2>&1
  [[ -f "${inspect}/alpha-post/images/fig1.png" ]] || fail "missing fig1.png"
  [[ -f "${inspect}/alpha-post/images/fig3.png" ]] || fail "missing fig3.png"
  [[ ! -e "${inspect}/alpha-post/images/fig2.jpg" ]] || fail "stale fig2.jpg kept"
  [[ -f "${inspect}/beta-post/images/beta.png" ]] || fail "beta-post clobbered"
  pass "isolated article replacement"
}

# Verify fail-closed guards on inputs, offline remote, and non-ff races.
test_fail_closed_guards() {
  local -r origin="${TMP_DIR}/origin.git"
  local -r work="${TMP_DIR}/work"
  local -r empty_dir="${TMP_DIR}/empty-imgs"
  local -r valid_imgs="${TMP_DIR}/valid-imgs"
  local -r bad_work="${TMP_DIR}/bad-work"
  local -r other_clone="${TMP_DIR}/other-clone"
  local count_before
  local count_after
  local other_sha=""
  local origin_sha=""

  mkdir -p "${empty_dir}" "${valid_imgs}"
  printf 'ok' >"${valid_imgs}/ok.png"

  count_before="$(git --git-dir="${origin}" rev-list --count blog-assets)"

  expect_failure_containing "Images directory not found" \
    bash "${ASSET_SCRIPT}" \
    --repo "${work}" --article "alpha-post" --images-dir "${TMP_DIR}/no-such-dir"
  expect_failure_containing "Images directory contains no regular files" \
    bash "${ASSET_SCRIPT}" \
    --repo "${work}" --article "alpha-post" --images-dir "${empty_dir}"
  expect_failure_containing "Invalid slug 'Bad_Slug'" \
    bash "${ASSET_SCRIPT}" \
    --repo "${work}" --article "Bad_Slug" --images-dir "${valid_imgs}"
  expect_failure_containing "Invalid slug '../escape'" \
    bash "${ASSET_SCRIPT}" \
    --repo "${work}" --article "../escape" --images-dir "${valid_imgs}"
  expect_failure_containing "ending in '-assets' are forbidden" \
    bash "${ASSET_SCRIPT}" \
    --repo "${work}" --article "bad-assets" --images-dir "${valid_imgs}"

  count_after="$(git --git-dir="${origin}" rev-list --count blog-assets)"
  if [[ "${count_before}" != "${count_after}" ]]; then
    fail "fail-closed guard mutated blog-assets"
  fi

  # Unreachable remote must fail closed without creating an orphan branch.
  git init "${bad_work}" >/dev/null 2>&1
  git -C "${bad_work}" remote add origin "${TMP_DIR}/missing-origin.git"
  expect_failure_containing \
    "Unable to query remote 'origin' for branch 'blog-assets'" \
    bash "${ASSET_SCRIPT}" \
    --repo "${bad_work}" --article "gamma-post" --images-dir "${valid_imgs}"
  if git -C "${bad_work}" show-ref --verify --quiet refs/heads/blog-assets; then
    fail "unreachable remote created local orphan blog-assets branch"
  fi

  # Simulate a genuine non-fast-forward race: commit concurrently in
  # other_clone, then push via a one-shot post-commit hook inside work after
  # publish-assets.sh commits locally but before it pushes to origin.
  git clone --branch blog-assets --single-branch "${origin}" "${other_clone}" \
    >/dev/null 2>&1
  git -C "${other_clone}" config user.name "Other"
  git -C "${other_clone}" config user.email "other@example.com"
  mkdir -p "${other_clone}/gamma-post/images"
  printf 'other' >"${other_clone}/gamma-post/images/other.png"
  git -C "${other_clone}" add gamma-post/images
  git -C "${other_clone}" commit -m "concurrent push" >/dev/null
  other_sha="$(git -C "${other_clone}" rev-parse HEAD)"

  cat >"${work}/.git/hooks/post-commit" <<EOF
#!/usr/bin/env bash
set -euo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR
rm -f "\$0"
git -C "${other_clone}" push origin HEAD:blog-assets >/dev/null 2>&1
EOF
  chmod +x "${work}/.git/hooks/post-commit"

  expect_failure_containing "rejected" bash "${ASSET_SCRIPT}" \
    --repo "${work}" --article "gamma-post" --images-dir "${valid_imgs}"
  rm -f "${work}/.git/hooks/post-commit"

  origin_sha="$(git --git-dir="${origin}" rev-parse refs/heads/blog-assets)"
  if [[ "${origin_sha}" != "${other_sha}" ]]; then
    fail "non-fast-forward push overwrote remote history"
  fi

  pass "fail-closed guards"
}

setup_repos
test_bootstrap_and_idempotency
test_update_isolation
test_fail_closed_guards
printf 'All publish-assets tests passed.\n'
