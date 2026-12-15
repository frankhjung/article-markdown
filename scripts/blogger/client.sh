#!/usr/bin/env bash
# Effectful Blogger client helpers for OAuth, scans, retries, and writes.
# Note: blogger_client_upsert_draft_post depends on
# blogger_plan_from_matches_json from scripts/blogger/plan.sh.

if ! declare -F log_error >/dev/null 2>&1; then
  log_error() {
    printf 'Error: %s\n' "$1" >&2
  }
fi

# Calculate backoff sleep duration for a given 1-based retry attempt.
blogger_client_retry_backoff() {
  local -r attempt="$1"
  local -r base="${BLOGGER_RETRY_BASE_SECONDS:-1}"
  local delay
  delay=$((base * (1 << (attempt - 1))))
  if ((delay > 0)); then
    sleep "${delay}"
  fi
}

# Extract an error summary from a JSON API response file.
blogger_client_extract_api_error() {
  local -r response_file="$1"
  local message
  message="$(
    jq -r '
      (.error.message // .error_description // .error // empty)
      | if type == "object" then (.message // tojson) else tostring end
    ' "${response_file}" 2>/dev/null || true
  )"
  if [[ -n "${message}" ]]; then
    printf '%s' "${message}"
  else
    head -c 512 "${response_file}" 2>/dev/null || true
  fi
}

# Execute a curl request with bounded retries on HTTP 429/5xx or transport
# errors. Writes response body to resp_file and returns non-zero on failure.
blogger_client_http_request_with_retry() {
  local -r resp_file="$1"
  local -r label="$2"
  shift 2
  local -r max_attempts=$((1 + ${MAX_RETRIES:-3}))
  local -r connect_timeout="${BLOGGER_CONNECT_TIMEOUT:-10}"
  local -r max_time="${BLOGGER_MAX_TIME:-30}"
  local attempt=1
  local http_code
  local curl_rc
  local err_msg

  while true; do
    if http_code="$(
      curl -sS --connect-timeout "${connect_timeout}" --max-time "${max_time}" \
        -o "${resp_file}" -w '%{http_code}' "$@"
    )"; then
      curl_rc=0
    else
      curl_rc=$?
      http_code="${http_code:-000}"
    fi

    if ((curl_rc == 0 && http_code >= 200 && http_code < 300)); then
      return 0
    fi

    if ((curl_rc == 0 && http_code >= 400 && http_code < 500 && http_code != 429)); then
      err_msg="$(blogger_client_extract_api_error "${resp_file}")"
      log_error "${label} failed (HTTP ${http_code}): ${err_msg}"
      return 1
    fi

    if ((attempt >= max_attempts)); then
      if ((curl_rc != 0)); then
        log_error "${label} transport failed (curl exit ${curl_rc}) after ${attempt} attempt(s)."
      else
        err_msg="$(blogger_client_extract_api_error "${resp_file}")"
        log_error "${label} failed (HTTP ${http_code}) after ${attempt} attempt(s): ${err_msg}"
      fi
      return 1
    fi

    blogger_client_retry_backoff "${attempt}"
    attempt=$((attempt + 1))
  done
}

# Exchange a Refresh Token for a short-lived OAuth 2.0 Access Token.
blogger_client_exchange_refresh_token() {
  local -r token_url="$1"
  local -r client_id="$2"
  local -r client_secret="$3"
  local -r refresh_token="$4"
  local -r work_dir="$5"
  local -r resp_file="${work_dir}/token_response.json"
  local access_token

  blogger_client_http_request_with_retry "${resp_file}" "Token exchange" \
    -X POST "${token_url}" \
    --data-urlencode "grant_type=refresh_token" \
    --data-urlencode "client_id=${client_id}" \
    --data-urlencode "client_secret=${client_secret}" \
    --data-urlencode "refresh_token=${refresh_token}"

  access_token="$(jq -r '.access_token // empty' "${resp_file}")"
  if [[ -z "${access_token}" ]]; then
    log_error "Token response did not include access_token."
    return 1
  fi

  printf '%s' "${access_token}"
}

# Scan all Blogger post pages and emit exact-title matches as JSON array.
blogger_client_scan_posts_by_title_json() {
  local -r api_base_url="$1"
  local -r blog_id="$2"
  local -r access_token="$3"
  local -r title="$4"
  local -r work_dir="$5"
  local -r resp_file="${work_dir}/list_response.json"
  local -r matches_ndjson="${work_dir}/matches.ndjson"
  local page_token=""
  local -a curl_args

  : >"${matches_ndjson}"

  while true; do
    curl_args=(
      -G
      -H "Authorization: Bearer ${access_token}"
      --data-urlencode "status=draft"
      --data-urlencode "status=live"
      --data-urlencode "status=scheduled"
      --data-urlencode "fetchBodies=false"
      --data-urlencode "maxResults=500"
    )
    if [[ -n "${page_token}" ]]; then
      curl_args+=(--data-urlencode "pageToken=${page_token}")
    fi
    curl_args+=("${api_base_url}/blogs/${blog_id}/posts")

    blogger_client_http_request_with_retry "${resp_file}" "Listing posts" \
      "${curl_args[@]}"

    jq -c --arg title "${title}" '
      .items[]?
      | select(.title == $title)
      | {
          id: ((.id // "") | tostring),
          status: ((.status // "") | tostring)
        }
    ' "${resp_file}" >>"${matches_ndjson}"

    page_token="$(jq -r '.nextPageToken // empty' "${resp_file}")"
    if [[ -z "${page_token}" ]]; then
      break
    fi
  done

  if [[ -s "${matches_ndjson}" ]]; then
    jq -cs '.' "${matches_ndjson}"
  else
    printf '[]'
  fi
}

# Create a Draft Post or update an existing Draft Post in place.
blogger_client_upsert_draft_post() {
  local -r api_base_url="$1"
  local -r blog_id="$2"
  local -r access_token="$3"
  local -r title="$4"
  local -r payload_json_file="$5"
  local existing_id="$6"
  local -r work_dir="$7"
  local -r resp_file="${work_dir}/write_response.json"
  local -r max_attempts=$((1 + ${MAX_RETRIES:-3}))
  local -r connect_timeout="${BLOGGER_CONNECT_TIMEOUT:-10}"
  local -r max_time="${BLOGGER_MAX_TIME:-30}"
  local attempt=1
  local method
  local url
  local action
  local http_code
  local curl_rc
  local err_msg
  local resp_status
  local summary
  local rescan_matches_json
  local rescan_plan
  local rescan_action
  local rescan_id
  local rescan_reason

  while true; do
    if [[ -n "${existing_id}" ]]; then
      method="PATCH"
      url="${api_base_url}/blogs/${blog_id}/posts/${existing_id}"
      action="Updated"
    else
      method="POST"
      url="${api_base_url}/blogs/${blog_id}/posts?isDraft=true"
      action="Created"
    fi

    if http_code="$(
      curl -sS --connect-timeout "${connect_timeout}" --max-time "${max_time}" \
        -o "${resp_file}" -w '%{http_code}' \
        -X "${method}" "${url}" \
        -H "Authorization: Bearer ${access_token}" \
        -H "Content-Type: application/json" \
        --data-binary "@${payload_json_file}"
    )"; then
      curl_rc=0
    else
      curl_rc=$?
      http_code="${http_code:-000}"
    fi

    if ((curl_rc == 0 && http_code >= 200 && http_code < 300)); then
      resp_status="$(jq -r '.status // empty' "${resp_file}")"
      if [[ "${resp_status}" != "DRAFT" ]]; then
        log_error "Expected status 'DRAFT' in Blogger response, got '${resp_status:-missing}'."
        return 1
      fi
      summary="$(
        jq -r '"\(.id // "unknown") title=\(.title // "") status=\(.status)"' \
          "${resp_file}"
      )"
      printf '%s Draft Post id=%s\n' "${action}" "${summary}"
      return 0
    fi

    if ((curl_rc == 0 && http_code >= 400 && http_code < 500 && http_code != 429)); then
      err_msg="$(blogger_client_extract_api_error "${resp_file}")"
      log_error "Publishing (${method}) failed (HTTP ${http_code}): ${err_msg}"
      return 1
    fi

    if ((attempt >= max_attempts)); then
      if ((curl_rc != 0)); then
        log_error "Publishing (${method}) transport failed (curl exit ${curl_rc}) after ${attempt} attempt(s)."
      else
        err_msg="$(blogger_client_extract_api_error "${resp_file}")"
        log_error "Publishing (${method}) failed (HTTP ${http_code}) after ${attempt} attempt(s): ${err_msg}"
      fi
      return 1
    fi

    blogger_client_retry_backoff "${attempt}"
    attempt=$((attempt + 1))

    if [[ "${method}" == "POST" ]] && ((curl_rc != 0 || http_code >= 500)); then
      rescan_matches_json="$(
        blogger_client_scan_posts_by_title_json \
          "${api_base_url}" "${blog_id}" "${access_token}" "${title}" "${work_dir}"
      )"
      rescan_plan="$(blogger_plan_from_matches_json "${title}" "${rescan_matches_json}")"
      rescan_action="$(jq -r '.action // "abort"' <<<"${rescan_plan}")"
      rescan_id="$(jq -r '.post_id // empty' <<<"${rescan_plan}")"
      rescan_reason="$(jq -r '.reason // "Unknown planning failure."' <<<"${rescan_plan}")"

      case "${rescan_action}" in
        abort)
          log_error "${rescan_reason}"
          return 1
          ;;
        update)
          if [[ -z "${rescan_id}" ]]; then
            log_error "Publish plan requested update after rescan without post_id."
            return 1
          fi
          existing_id="${rescan_id}"
          ;;
        create)
          existing_id=""
          ;;
        *)
          log_error "Unknown publish plan action after rescan: ${rescan_action}"
          return 1
          ;;
      esac
    fi
  done
}
