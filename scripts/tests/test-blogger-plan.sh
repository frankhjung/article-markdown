#!/usr/bin/env bash
# Offline unit tests for scripts/blogger/plan.sh.

set -Eeuo pipefail
shopt -s inherit_errexit
IFS=$'\n\t'

SCRIPT_DIR="$(CDPATH="" cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT="$(CDPATH="" cd -- "${SCRIPT_DIR}/../.." && pwd -P)"
PLAN_MODULE="${REPO_ROOT}/scripts/blogger/plan.sh"

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

pass() {
  printf 'PASS: %s\n' "$1"
}

assert_json_field() {
  local -r json="$1"
  local -r query="$2"
  local -r expected="$3"
  local actual
  actual="$(jq -r "${query}" <<<"${json}")"
  if [[ "${actual}" != "${expected}" ]]; then
    fail "expected ${query}=${expected}, got ${actual}"
  fi
}

# shellcheck disable=SC1090,SC1091
source "${PLAN_MODULE}"

test_create_when_no_matches() {
  local plan_json
  plan_json="$(blogger_plan_from_matches_json "Title A" '[]')"

  assert_json_field "${plan_json}" '.action' 'create'
  assert_json_field "${plan_json}" '.post_id // "null"' 'null'
  pass "create when no matches"
}

test_update_when_single_draft() {
  local plan_json
  plan_json="$(
    blogger_plan_from_matches_json "Title B" \
      '[{"id":"123","status":"DRAFT"}]'
  )"

  assert_json_field "${plan_json}" '.action' 'update'
  assert_json_field "${plan_json}" '.post_id' '123'
  pass "update when single draft"
}

test_abort_when_multiple_drafts() {
  local plan_json
  plan_json="$(
    blogger_plan_from_matches_json "Title C" \
      '[{"id":"1","status":"DRAFT"},{"id":"2","status":"DRAFT"}]'
  )"

  assert_json_field "${plan_json}" '.action' 'abort'
  [[ "$(jq -r '.reason' <<<"${plan_json}")" == *"Multiple Draft Posts"* ]] ||
    fail "expected multiple drafts reason"
  pass "abort when multiple drafts"
}

test_abort_when_non_draft_exists() {
  local plan_json
  plan_json="$(
    blogger_plan_from_matches_json "Title D" \
      '[{"id":"1","status":"LIVE"},{"id":"2","status":"DRAFT"}]'
  )"

  assert_json_field "${plan_json}" '.action' 'abort'
  [[ "$(jq -r '.reason' <<<"${plan_json}")" == *"non-draft Post"* ]] ||
    fail "expected non-draft reason"
  pass "abort when non-draft exists"
}

test_abort_when_input_is_invalid_json() {
  local plan_json
  plan_json="$(blogger_plan_from_matches_json "Title E" '{invalid-json')"

  assert_json_field "${plan_json}" '.action' 'abort'
  assert_json_field "${plan_json}" '.matches | length' '0'
  [[ "$(jq -r '.reason' <<<"${plan_json}")" == *"Invalid match input JSON"* ]] ||
    fail "expected invalid json reason"
  pass "abort when input is invalid json"
}

test_abort_when_scheduled_or_unknown_status() {
  local plan_json
  plan_json="$(
    blogger_plan_from_matches_json "Title F" '[{"id":"9","status":"SCHEDULED"}]'
  )"
  assert_json_field "${plan_json}" '.action' 'abort'
  [[ "$(jq -r '.reason' <<<"${plan_json}")" == *"status=SCHEDULED"* ]] ||
    fail "expected scheduled status reason"

  plan_json="$(
    blogger_plan_from_matches_json "Title F" '[{"id":"10","status":"UNKNOWN"}]'
  )"
  assert_json_field "${plan_json}" '.action' 'abort'
  [[ "$(jq -r '.reason' <<<"${plan_json}")" == *"status=UNKNOWN"* ]] ||
    fail "expected unknown status reason"
  pass "abort when scheduled or unknown status"
}

test_abort_when_input_is_non_array_json() {
  local payload
  local plan_json
  for payload in '{}' 'null' '"oops"'; do
    plan_json="$(blogger_plan_from_matches_json "Title G" "${payload}")"
    assert_json_field "${plan_json}" '.action' 'abort'
    [[ "$(jq -r '.reason' <<<"${plan_json}")" == *"Invalid match input JSON"* ]] ||
      fail "expected invalid json reason for ${payload}"
  done
  pass "abort when input is non-array json"
}

test_abort_when_draft_missing_id() {
  local plan_json
  plan_json="$(
    blogger_plan_from_matches_json "Title H" '[{"id":"","status":"DRAFT"}]'
  )"
  assert_json_field "${plan_json}" '.action' 'abort'
  [[ "$(jq -r '.reason' <<<"${plan_json}")" == *"missing id"* ]] ||
    fail "expected missing id reason for empty id"

  plan_json="$(
    blogger_plan_from_matches_json "Title H" '[{"status":"DRAFT"}]'
  )"
  assert_json_field "${plan_json}" '.action' 'abort'
  [[ "$(jq -r '.reason' <<<"${plan_json}")" == *"missing id"* ]] ||
    fail "expected missing id reason for omitted id"
  pass "abort when draft missing id"
}

main() {
  test_create_when_no_matches
  test_update_when_single_draft
  test_abort_when_multiple_drafts
  test_abort_when_non_draft_exists
  test_abort_when_input_is_invalid_json
  test_abort_when_scheduled_or_unknown_status
  test_abort_when_input_is_non_array_json
  test_abort_when_draft_missing_id
  printf 'All plan stage tests passed.\n'
}

main "$@"
