#!/usr/bin/env bash
# End-to-end R Markdown HTML to Blogger payload round-trip test.

set -Eeuo pipefail
shopt -s inherit_errexit
IFS=$'\n\t'

SCRIPT_DIR="$(CDPATH="" cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT="$(CDPATH="" cd -- "${SCRIPT_DIR}/../.." && pwd -P)"
TMP_DIR="$(mktemp -d)"
readonly SCRIPT_DIR REPO_ROOT TMP_DIR

# Remove temporary files and copied build workspace created during the test.
cleanup() {
  rm -rf "${TMP_DIR}"
}
trap cleanup EXIT INT TERM

# Emit a failure message to stderr and exit non-zero.
fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

# Verify required make, R, and rmarkdown tooling is available before rendering.
check_dependencies() {
  command -v make >/dev/null 2>&1 || fail "make is required"
  command -v R >/dev/null 2>&1 || fail "R is required"
  R --quiet --slave --vanilla -e \
    'quit(status = if (requireNamespace("rmarkdown", quietly = TRUE)) 0 else 1)' \
    >/dev/null 2>&1 || fail "rmarkdown is required for round-trip rendering"
}

# Render test-rmd inside an isolated directory and validate payload extraction.
main() {
  check_dependencies

  # shellcheck source=scripts/blogger/payload.sh
  source "${REPO_ROOT}/scripts/blogger/payload.sh"

  local -r work_rmd="${TMP_DIR}/test-rmd"
  local -r build_log="${TMP_DIR}/build.log"
  cp -R "${REPO_ROOT}/test-rmd" "${work_rmd}"

  make -C "${work_rmd}" clean >/dev/null
  if ! IMAGE_BASE_URL="https://example.com/blog" \
    make -C "${work_rmd}" -B article.html >"${build_log}" 2>&1; then
    cat "${build_log}" >&2
    fail "test-rmd article.html render failed"
  fi

  if grep -Fq 'Deprecated: --mathjax' "${build_log}"; then
    cat "${build_log}" >&2
    fail "Pandoc emitted deprecated --mathjax warning"
  fi

  local -r payload="${TMP_DIR}/payload.html"
  blogger_payload_extract_post_payload \
    "${work_rmd}/public/article.html" "${payload}"
  blogger_payload_validate_post_payload "${payload}" "false" "1000000"

  if grep -Eqi '<header[^>]*id=["'\'']title-block-header["'\'']' "${payload}"; then
    fail "title-block header survived payload extraction"
  fi
  if ! grep -qi 'MathJax' "${payload}"; then
    fail "MathJax loader script missing from extracted payload"
  fi
  if ! grep -q 'src="https://example.com/blog/images/' "${payload}"; then
    fail "rewritten HTTPS image URLs missing from extracted payload"
  fi

  printf 'PASS: R Markdown payload round-trip\n'
}

main "$@"
