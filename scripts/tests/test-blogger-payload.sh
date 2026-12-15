#!/usr/bin/env bash
# Offline unit tests for scripts/blogger/payload.sh.

set -Eeuo pipefail
shopt -s inherit_errexit
IFS=$'\n\t'

SCRIPT_DIR="$(CDPATH="" cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT="$(CDPATH="" cd -- "${SCRIPT_DIR}/../.." && pwd -P)"
PAYLOAD_MODULE="${REPO_ROOT}/scripts/blogger/payload.sh"
TMP_DIR="$(mktemp -d)"

cleanup() {
  rm -rf "${TMP_DIR}"
}
trap cleanup EXIT INT TERM

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

pass() {
  printf 'PASS: %s\n' "$1"
}

assert_contains() {
  local -r haystack="$1"
  local -r needle="$2"
  if [[ "${haystack}" != *"${needle}"* ]]; then
    fail "expected output to contain '${needle}', got: ${haystack}"
  fi
}

assert_not_contains() {
  local -r haystack="$1"
  local -r needle="$2"
  if [[ "${haystack}" == *"${needle}"* ]]; then
    fail "expected output not to contain '${needle}', got: ${haystack}"
  fi
}

# shellcheck disable=SC1090,SC1091
source "${PAYLOAD_MODULE}"

test_extract_payload_contract() {
  local -r source_file="${TMP_DIR}/source.html"
  local -r payload_file="${TMP_DIR}/payload.html"
  local payload

  cat >"${source_file}" <<'EOF'
<!doctype html><html><head><style>.x{color:red}</style><script src="https://cdn.example.com/a.js"></script><script src="http://bad.example.com/b.js"></script></head><body><header id="title-block-header"><h1>Title</h1></header><p>Hello</p><style>.y{display:none}</style><img src="https://example.com/image.jpg"></body></html>
EOF

  blogger_payload_extract_post_payload "${source_file}" "${payload_file}"
  payload="$(cat "${payload_file}")"

  assert_contains "${payload}" "https://cdn.example.com/a.js"
  assert_not_contains "${payload}" "http://bad.example.com/b.js"
  assert_not_contains "${payload}" "title-block-header"
  assert_not_contains "${payload}" ".x{color:red}"
  assert_not_contains "${payload}" ".y{display:none}"
  assert_contains "${payload}" "<p>Hello</p>"
  pass "extract payload contract"
}

test_validate_payload_contract() {
  local -r valid_payload="${TMP_DIR}/valid_payload.html"
  local -r invalid_script_payload="${TMP_DIR}/invalid_script_payload.html"
  local -r invalid_img_payload="${TMP_DIR}/invalid_img_payload.html"
  local error_output

  cat >"${valid_payload}" <<'EOF'
<script src="https://cdn.example.com/app.js"></script>
<img src="https://example.com/a.jpg">
<img src="data:image/png;base64,abc">
<img src="images/banner.jpg">
EOF
  blogger_payload_validate_post_payload "${valid_payload}" "true" "1000000"

  cat >"${invalid_script_payload}" <<'EOF'
<script src="http://cdn.example.com/app.js"></script>
EOF
  if error_output="$(
    blogger_payload_validate_post_payload "${invalid_script_payload}" "false" \
      "1000000" 2>&1
  )"; then
    fail "expected invalid http script src to fail"
  fi
  assert_contains "${error_output}" "Non-HTTPS <script src>"

  cat >"${invalid_img_payload}" <<'EOF'
<img src="ftp://example.com/a.jpg">
EOF
  if error_output="$(
    blogger_payload_validate_post_payload "${invalid_img_payload}" "false" \
      "1000000" 2>&1
  )"; then
    fail "expected invalid img src to fail"
  fi
  assert_contains "${error_output}" "Disallowed <img src>"

  local -r empty_payload="${TMP_DIR}/empty_payload.html"
  printf '   \n' >"${empty_payload}"
  if error_output="$(
    blogger_payload_validate_post_payload "${empty_payload}" "false" \
      "1000000" 2>&1
  )"; then
    fail "expected empty payload to fail"
  fi
  assert_contains "${error_output}" "Extracted Post Payload is empty"

  local -r oversized_payload="${TMP_DIR}/oversized_payload.html"
  printf '<p>0123456789</p>\n' >"${oversized_payload}"
  if error_output="$(
    blogger_payload_validate_post_payload "${oversized_payload}" "false" \
      "10" 2>&1
  )"; then
    fail "expected oversized payload to fail"
  fi
  assert_contains "${error_output}" "exceeds 10-byte limit"

  local -r missing_img_src="${TMP_DIR}/missing_img_src.html"
  printf '<img alt="no-src">\n' >"${missing_img_src}"
  if error_output="$(
    blogger_payload_validate_post_payload "${missing_img_src}" "false" \
      "1000000" 2>&1
  )"; then
    fail "expected missing img src to fail"
  fi
  assert_contains "${error_output}" "missing a src attribute"

  local -r empty_img_src="${TMP_DIR}/empty_img_src.html"
  printf '<img src="">\n' >"${empty_img_src}"
  if error_output="$(
    blogger_payload_validate_post_payload "${empty_img_src}" "false" \
      "1000000" 2>&1
  )"; then
    fail "expected empty img src to fail"
  fi
  assert_contains "${error_output}" "missing a src attribute"

  local -r empty_script_src="${TMP_DIR}/empty_script_src.html"
  printf '<script src=""></script>\n' >"${empty_script_src}"
  if error_output="$(
    blogger_payload_validate_post_payload "${empty_script_src}" "false" \
      "1000000" 2>&1
  )"; then
    fail "expected empty script src to fail"
  fi
  assert_contains "${error_output}" "empty src attribute"

  local -r relative_img_payload="${TMP_DIR}/relative_img_payload.html"
  printf '<img src="images/banner.jpg">\n' >"${relative_img_payload}"
  if error_output="$(
    blogger_payload_validate_post_payload "${relative_img_payload}" "false" \
      "1000000" 2>&1
  )"; then
    fail "expected relative img src to fail when disallowed"
  fi
  assert_contains "${error_output}" "Disallowed <img src>"

  pass "validate payload contract"
}

test_build_payload_json() {
  local -r payload_file="${TMP_DIR}/payload_for_json.html"
  local -r output_json="${TMP_DIR}/payload.json"
  local labels_json

  cat >"${payload_file}" <<'EOF'
<p>Body</p>
EOF

  blogger_payload_build_json \
    "Sample Post" "  a, b ,,c  " "${payload_file}" "${output_json}"

  labels_json="$(jq -c '.labels' "${output_json}")"
  [[ "${labels_json}" == '["a","b","c"]' ]] || fail "unexpected labels: ${labels_json}"
  [[ "$(jq -r '.title' "${output_json}")" == "Sample Post" ]] || fail "unexpected title"
  [[ "$(jq -r '.content' "${output_json}")" == "<p>Body</p>" ]] || fail "unexpected content"

  local -r empty_labels_json="${TMP_DIR}/empty_labels.json"
  blogger_payload_build_json \
    "Sample Post" "" "${payload_file}" "${empty_labels_json}"
  labels_json="$(jq -c '.labels' "${empty_labels_json}")"
  [[ "${labels_json}" == '[]' ]] || fail "expected empty labels array, got: ${labels_json}"

  pass "build payload json"
}

main() {
  test_extract_payload_contract
  test_validate_payload_contract
  test_build_payload_json
  printf 'All payload stage tests passed.\n'
}

main "$@"
