#!/usr/bin/env bash
# Publish an HTML Article to Blogger via Google Blogger API v3.
#
# Enforces strictly draft-only repository Publishing Rules:
#   1. Extract inner body + external HTTPS <head> scripts; drop <style> and
#      <header id="title-block-header">...</header>.
#   2. Validate Post Payload (non-empty, <= 1 MB, https-only <script src>,
#      valid <img src> schemes).
#   3. Scan all pages across draft, live, and scheduled Posts by exact title:
#      - Any LIVE or SCHEDULED match -> abort without writing.
#      - Multiple DRAFT matches -> abort without writing.
#      - Single DRAFT match -> PATCH in place.
#      - No match -> POST ?isDraft=true.

set -Eeuo pipefail
shopt -s inherit_errexit
IFS=$'\n\t'

readonly DEFAULT_API_BASE_URL="https://www.googleapis.com/blogger/v3"
readonly DEFAULT_TOKEN_URL="https://oauth2.googleapis.com/token"
readonly MAX_PAYLOAD_BYTES=1000000
readonly MAX_RETRIES=3

WORK_DIR=""

# Remove the temporary working directory on exit or interrupt.
cleanup() {
  if [[ -n "${WORK_DIR}" && -d "${WORK_DIR}" ]]; then
    rm -rf "${WORK_DIR}"
  fi
}

trap 'cleanup' EXIT INT TERM

# Print CLI usage instructions to stdout.
usage() {
  cat <<'EOF'
Usage: publish-blogger.sh [OPTIONS]

Publish a Compiled Article HTML file to Blogger as a Draft Post.

Required options:
  --source-file <path>      Path to the Compiled Article HTML file
  --title <title>           Target Post title

Optional credentials (default to environment variables):
  --blog-id <id>            Blogger Blog ID (BLOGGER_BLOG_ID or BLOG_ID)
  --client-id <id>          OAuth Client ID (BLOGGER_CLIENT_ID or CLIENT_ID)
  --client-secret <secret>  OAuth Client Secret (BLOGGER_CLIENT_SECRET or
                            CLIENT_SECRET)
  --refresh-token <token>   OAuth Refresh Token (BLOGGER_REFRESH_TOKEN or
                            REFRESH_TOKEN)

Other options:
  --labels <csv>            Comma-separated Blogger Labels (empty sends [])
  --preflight               Validate payload, OAuth, and title collision rules
                            without mutating Blogger
  --dry-run                 Validate and print JSON Post Payload locally without
                            calling Blogger or OAuth endpoints
  --api-base-url <url>      Override Blogger API base URL
  --token-url <url>         Override OAuth 2.0 token endpoint URL
  -h, --help                Show this help message and exit
EOF
}

# Print an error message to stderr.
log_error() {
  printf 'Error: %s\n' "$1" >&2
}

# Ensure required CLI utilities are available before execution.
require_tools() {
  local tool
  for tool in awk sed curl jq wc; do
    if ! command -v "${tool}" >/dev/null 2>&1; then
      log_error "Required tool '${tool}' is not installed."
      return 1
    fi
  done
}

# Calculate backoff sleep duration for a given 1-based retry attempt.
retry_backoff() {
  local -r attempt="$1"
  local -r base="${BLOGGER_RETRY_BASE_SECONDS:-1}"
  local delay
  delay=$((base * (1 << (attempt - 1))))
  if ((delay > 0)); then
    sleep "${delay}"
  fi
}

# Extract an error summary from a JSON API response file.
extract_api_error() {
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

# Execute a curl request with bounded retries on HTTP 429/5xx or transport errors.
# Writes HTTP response body to resp_file and echoes final HTTP status code.
http_request_with_retry() {
  local -r resp_file="$1"
  local -r label="$2"
  shift 2
  local -r max_attempts=$((1 + MAX_RETRIES))
  local attempt=1
  local http_code
  local curl_rc
  local err_msg

  while true; do
    if http_code="$(curl -sS -o "${resp_file}" -w '%{http_code}' "$@")"; then
      curl_rc=0
    else
      curl_rc=$?
      http_code="${http_code:-000}"
    fi

    if ((curl_rc == 0 && http_code >= 200 && http_code < 300)); then
      return 0
    fi

    # Do not retry terminal 4xx errors other than 429 Too Many Requests.
    if ((curl_rc == 0 && http_code >= 400 && http_code < 500 && http_code != 429)); then
      err_msg="$(extract_api_error "${resp_file}")"
      log_error "${label} failed (HTTP ${http_code}): ${err_msg}"
      return 1
    fi

    if ((attempt >= max_attempts)); then
      if ((curl_rc != 0)); then
        log_error "${label} transport failed (curl exit ${curl_rc}) after ${attempt} attempt(s)."
      else
        err_msg="$(extract_api_error "${resp_file}")"
        log_error "${label} failed (HTTP ${http_code}) after ${attempt} attempt(s): ${err_msg}"
      fi
      return 1
    fi

    retry_backoff "${attempt}"
    attempt=$((attempt + 1))
  done
}

# Extract Post Payload HTML from a Compiled Article HTML file.
# Keeps external HTTPS <script src="https://...">...</script> from <head>
# and inner <body> content minus <header id="title-block-header">...</header>
# and any <style>...</style> blocks.
extract_post_payload() {
  local -r source_file="$1"
  local -r out_file="$2"

  # Ensure structural boundary tags (<head>, <body>, <script>, <style>, <header>)
  # start on their own lines when HTML input is compacted or single-line.
  sed -E \
    -e 's@(<(head|body)[^>]*>)([^[:space:]])@\1\n\3@gI' \
    -e 's@([^[:space:]])(</?(head|body|script|style|header)([[:space:]>]))@\1\n\2@gI' \
    -e 's@(</(head|body|script|style|header)>)([^[:space:]])@\1\n\3@gI' \
    "${source_file}" |
    awk '
    BEGIN {
      in_head = 0
      in_head_script = 0
      head_script = ""
      in_body = 0
      skip_header = 0
      skip_style = 0
    }

    function lower(s) {
      return tolower(s)
    }

    !in_head && !in_body && lower($0) ~ /<head([[:space:]>]|$)/ {
      in_head = 1
      if (lower($0) ~ /<\/head>/) {
        in_head = 0
      }
      next
    }

    in_head {
      if (lower($0) ~ /<\/head>/) {
        if (in_head_script) {
          in_head_script = 0
          head_script = ""
        }
        in_head = 0
        next
      }

      if (in_head_script) {
        head_script = head_script "\n" $0
        if (lower($0) ~ /<\/script>/) {
          if (lower(head_script) ~ /^[[:space:]]*<script[^>]*[[:space:]]src=["'\'']https:\/\//) {
            print head_script
          }
          in_head_script = 0
          head_script = ""
        }
        next
      }

      if (lower($0) ~ /<script([[:space:]>]|$)/) {
        head_script = $0
        if (lower($0) ~ /<\/script>/) {
          if (lower(head_script) ~ /^[[:space:]]*<script[^>]*[[:space:]]src=["'\'']https:\/\//) {
            print head_script
          }
          head_script = ""
        } else {
          in_head_script = 1
        }
        next
      }
      next
    }

    !in_body && lower($0) ~ /<body([[:space:]>]|$)/ {
      in_body = 1
      line = $0
      sub(/^.*<[bB][oO][dD][yY][^>]*>/, "", line)
      if (line == "") {
        next
      }
      $0 = line
    }

    in_body {
      if (lower($0) ~ /<\/body>/) {
        line = $0
        sub(/<\/[bB][oO][dD][yY]>.*$/, "", line)
        in_body = 0
        if (line != "" && !skip_header && !skip_style) {
          print line
        }
        next
      }

      if (skip_style) {
        if (lower($0) ~ /<\/style>/) {
          skip_style = 0
        }
        next
      }

      if (skip_header) {
        if (lower($0) ~ /<\/header>/) {
          skip_header = 0
        }
        next
      }

      if (lower($0) ~ /^[[:space:]]*<style([[:space:]>]|$)/) {
        if (lower($0) !~ /<\/style>/) {
          skip_style = 1
        }
        next
      }

      if (lower($0) ~ /<header[^>]*[[:space:]]id=["'\'']title-block-header["'\'']/) {
        if (lower($0) !~ /<\/header>/) {
          skip_header = 1
        }
        next
      }

      print $0
    }
  ' >"${out_file}"

  # Trim leading and trailing blank lines without rewriting inner spacing.
  sed -i -e :a -e '/^\n*$/{$d;N;ba' -e '}' "${out_file}"
  if [[ -s "${out_file}" ]]; then
    sed -i '1{/^[[:space:]]*$/d;}' "${out_file}"
  fi
}

# Extract src attribute values for all <tag_name ...> tags in an HTML file.
extract_tag_srcs() {
  local -r html_file="$1"
  local -r tag_name="$2"
  local -r emit_missing="$3"

  awk -v tag_name="${tag_name}" -v emit_missing="${emit_missing}" '
    BEGIN {
      in_tag = 0
      tag = ""
      open_re = "<" tolower(tag_name) "([[:space:]]|>)"
    }
    {
      line = $0
      while (line != "") {
        if (!in_tag) {
          if (match(tolower(line), open_re)) {
            line = substr(line, RSTART)
            if (match(line, />/)) {
              tag_end = RSTART
              tag = substr(line, 1, tag_end)
              line = substr(line, tag_end + 1)
              process_tag(tag)
            } else {
              tag = line
              in_tag = 1
              line = ""
            }
          } else {
            line = ""
          }
        } else {
          if (match(line, />/)) {
            tag_end = RSTART
            tag = tag " " substr(line, 1, tag_end)
            in_tag = 0
            line = substr(line, tag_end + 1)
            process_tag(tag)
            tag = ""
          } else {
            tag = tag " " line
            line = ""
          }
        }
      }
    }
    function process_tag(t,    m) {
      if (match(t, /[[:space:]]src="[^"]*"/)) {
        m = substr(t, RSTART, RLENGTH)
        sub(/^[[:space:]]src="/, "", m)
        sub(/"$/, "", m)
        print m
      } else if (match(t, /[[:space:]]src='\''[^'\'']*'\''/)) {
        m = substr(t, RSTART, RLENGTH)
        sub(/^[[:space:]]src='\''/, "", m)
        sub(/'\''$/, "", m)
        print m
      } else if (emit_missing == "true") {
        print "__MISSING_SRC__"
      }
    }
  ' "${html_file}"
}

# Validate extracted Post Payload invariants prior to any network or git mutation.
validate_post_payload() {
  local -r payload_file="$1"
  local -r allow_relative_images="$2"
  local byte_size
  local script_srcs
  local img_srcs
  local src

  if [[ ! -s "${payload_file}" ]] || ! grep -q '[^[:space:]]' "${payload_file}"; then
    log_error "Extracted Post Payload is empty after stripping wrappers."
    return 1
  fi

  byte_size="$(wc -c <"${payload_file}" | tr -d '[:space:]')"
  if ((byte_size > MAX_PAYLOAD_BYTES)); then
    log_error "Post Payload (${byte_size} bytes) exceeds ${MAX_PAYLOAD_BYTES}-byte limit."
    return 1
  fi

  script_srcs="$(extract_tag_srcs "${payload_file}" "script" "false")"
  if [[ -n "${script_srcs}" ]]; then
    while IFS= read -r src; do
      if [[ "${src}" != https://* ]]; then
        log_error "Non-HTTPS <script src> in Post Payload: ${src}"
        return 1
      fi
    done <<<"${script_srcs}"
  fi

  img_srcs="$(extract_tag_srcs "${payload_file}" "img" "true")"
  if [[ -n "${img_srcs}" ]]; then
    while IFS= read -r src; do
      if [[ "${src}" == "__MISSING_SRC__" || -z "${src}" ]]; then
        log_error "<img> tag in Post Payload is missing a src attribute."
        return 1
      elif [[ "${src}" == https://* || "${src}" == data:image/* ]]; then
        continue
      elif [[ "${allow_relative_images}" == "true" &&
        "${src}" =~ ^images/[^/]+$ &&
        "${src}" != *".."* ]]; then
        continue
      else
        log_error "Disallowed <img src> in Post Payload: ${src}"
        return 1
      fi
    done <<<"${img_srcs}"
  fi
}

# Exchange a Refresh Token for a short-lived OAuth 2.0 Access Token.
exchange_refresh_token() {
  local -r token_url="$1"
  local -r client_id="$2"
  local -r client_secret="$3"
  local -r refresh_token="$4"
  local -r resp_file="${WORK_DIR}/token_response.json"
  local access_token

  http_request_with_retry "${resp_file}" "Token exchange" \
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

# Scan all Blogger post pages (draft, live, scheduled) for exact title matches.
# Prints one "<id>\t<status>" line per match across all pages.
scan_posts_by_title() {
  local -r api_base_url="$1"
  local -r blog_id="$2"
  local -r access_token="$3"
  local -r title="$4"
  local -r resp_file="${WORK_DIR}/list_response.json"
  local page_token=""
  local page_matches
  local -a curl_args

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

    http_request_with_retry "${resp_file}" "Listing posts" "${curl_args[@]}"

    page_matches="$(
      jq -r --arg title "${title}" '
        .items[]? | select(.title == $title) | "\(.id)\t\(.status)"
      ' "${resp_file}"
    )"
    if [[ -n "${page_matches}" ]]; then
      printf '%s\n' "${page_matches}"
    fi

    page_token="$(jq -r '.nextPageToken // empty' "${resp_file}")"
    if [[ -z "${page_token}" ]]; then
      return 0
    fi
  done
}

# Evaluate all exact title matches and return "POST\t" or "PATCH\t<id>".
# Aborts on any LIVE/SCHEDULED match or > 1 DRAFT match.
evaluate_post_matches() {
  local -r title="$1"
  local -r matches="$2"
  local -a draft_ids=()
  local -a non_draft_entries=()
  local post_id
  local post_status

  if [[ -n "${matches}" ]]; then
    while IFS=$'\t' read -r post_id post_status; do
      [[ -n "${post_id}" ]] || continue
      if [[ "${post_status}" == "DRAFT" ]]; then
        draft_ids+=("${post_id}")
      else
        non_draft_entries+=("id=${post_id} status=${post_status}")
      fi
    done <<<"${matches}"
  fi

  if ((${#non_draft_entries[@]} > 0)); then
    log_error "Refusing to modify non-draft Post(s) titled '${title}': ${non_draft_entries[*]}"
    return 1
  fi

  if ((${#draft_ids[@]} > 1)); then
    log_error "Multiple Draft Posts (${#draft_ids[@]}) share title '${title}': ${draft_ids[*]}"
    return 1
  fi

  if ((${#draft_ids[@]} == 1)); then
    printf 'PATCH\t%s\n' "${draft_ids[0]}"
  else
    printf 'POST\t\n'
  fi
}

# Build the JSON post body from extracted Post Payload HTML via jq --rawfile.
# Always emits an explicit labels array (including [] when labels_csv is empty).
build_payload() {
  local -r title="$1"
  local -r labels_csv="$2"
  local -r payload_html_file="$3"
  local -r payload_json_file="$4"

  jq -n \
    --arg title "${title}" \
    --arg labels_csv "${labels_csv}" \
    --rawfile content "${payload_html_file}" \
    '{
      title: $title,
      content: $content,
      labels: (
        $labels_csv
        | split(",")
        | map(gsub("^\\s+|\\s+$"; ""))
        | map(select(length > 0))
      )
    }' >"${payload_json_file}"
}

# Create a Draft Post (POST) or update an existing Draft Post in place (PATCH).
# Handles bounded retries and re-scans by title if POST returns 5xx/transport error.
upsert_draft_post() {
  local -r api_base_url="$1"
  local -r blog_id="$2"
  local -r access_token="$3"
  local -r title="$4"
  local -r payload_json_file="$5"
  local existing_id="$6"
  local -r resp_file="${WORK_DIR}/write_response.json"
  local -r max_attempts=$((1 + MAX_RETRIES))
  local attempt=1
  local method
  local url
  local action
  local http_code
  local curl_rc
  local err_msg
  local resp_status
  local summary
  local rescan_matches
  local rescan_plan
  local rescan_action
  local rescan_id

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
      curl -sS -o "${resp_file}" -w '%{http_code}' \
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
      err_msg="$(extract_api_error "${resp_file}")"
      log_error "Publishing (${method}) failed (HTTP ${http_code}): ${err_msg}"
      return 1
    fi

    if ((attempt >= max_attempts)); then
      if ((curl_rc != 0)); then
        log_error "Publishing (${method}) transport failed (curl exit ${curl_rc}) after ${attempt} attempt(s)."
      else
        err_msg="$(extract_api_error "${resp_file}")"
        log_error "Publishing (${method}) failed (HTTP ${http_code}) after ${attempt} attempt(s): ${err_msg}"
      fi
      return 1
    fi

    retry_backoff "${attempt}"
    attempt=$((attempt + 1))

    # Guard non-idempotent POST against creating duplicate drafts after 5xx.
    if [[ "${method}" == "POST" ]] && ((curl_rc != 0 || http_code >= 500)); then
      rescan_matches="$(
        scan_posts_by_title "${api_base_url}" "${blog_id}" "${access_token}" "${title}"
      )"
      rescan_plan="$(evaluate_post_matches "${title}" "${rescan_matches}")"
      IFS=$'\t' read -r rescan_action rescan_id <<<"${rescan_plan}"
      if [[ "${rescan_action}" == "PATCH" && -n "${rescan_id}" ]]; then
        existing_id="${rescan_id}"
      fi
    fi
  done
}

main() {
  local source_file=""
  local title=""
  local labels=""
  local preflight="false"
  local dry_run="false"
  local blog_id="${BLOGGER_BLOG_ID:-${BLOG_ID:-}}"
  local client_id="${BLOGGER_CLIENT_ID:-${CLIENT_ID:-}}"
  local client_secret="${BLOGGER_CLIENT_SECRET:-${CLIENT_SECRET:-}}"
  local refresh_token="${BLOGGER_REFRESH_TOKEN:-${REFRESH_TOKEN:-}}"
  local api_base_url="${BLOGGER_API_BASE_URL:-${DEFAULT_API_BASE_URL}}"
  local token_url="${OAUTH_TOKEN_URL:-${DEFAULT_TOKEN_URL}}"

  while (($# > 0)); do
    case "$1" in
      --source-file)
        [[ $# -ge 2 ]] || {
          log_error "--source-file requires a value."
          return 2
        }
        source_file="$2"
        shift 2
        ;;
      --title)
        [[ $# -ge 2 ]] || {
          log_error "--title requires a value."
          return 2
        }
        title="$2"
        shift 2
        ;;
      --labels)
        [[ $# -ge 2 ]] || {
          log_error "--labels requires a value."
          return 2
        }
        labels="$2"
        shift 2
        ;;
      --blog-id)
        [[ $# -ge 2 ]] || {
          log_error "--blog-id requires a value."
          return 2
        }
        blog_id="$2"
        shift 2
        ;;
      --client-id)
        [[ $# -ge 2 ]] || {
          log_error "--client-id requires a value."
          return 2
        }
        client_id="$2"
        shift 2
        ;;
      --client-secret)
        [[ $# -ge 2 ]] || {
          log_error "--client-secret requires a value."
          return 2
        }
        client_secret="$2"
        shift 2
        ;;
      --refresh-token)
        [[ $# -ge 2 ]] || {
          log_error "--refresh-token requires a value."
          return 2
        }
        refresh_token="$2"
        shift 2
        ;;
      --api-base-url)
        [[ $# -ge 2 ]] || {
          log_error "--api-base-url requires a value."
          return 2
        }
        api_base_url="$2"
        shift 2
        ;;
      --token-url)
        [[ $# -ge 2 ]] || {
          log_error "--token-url requires a value."
          return 2
        }
        token_url="$2"
        shift 2
        ;;
      --preflight)
        preflight="true"
        shift
        ;;
      --dry-run)
        dry_run="true"
        shift
        ;;
      -h | --help)
        usage
        return 0
        ;;
      *)
        log_error "Unknown option: $1"
        usage >&2
        return 2
        ;;
    esac
  done

  if [[ -z "${source_file}" || -z "${title}" ]]; then
    log_error "--source-file and --title are required."
    return 2
  fi
  if [[ ! -r "${source_file}" ]]; then
    log_error "Source file is missing or unreadable: ${source_file}"
    return 2
  fi

  require_tools
  WORK_DIR="$(mktemp -d)"

  local -r payload_html_file="${WORK_DIR}/payload.html"
  local -r payload_json_file="${WORK_DIR}/payload.json"
  extract_post_payload "${source_file}" "${payload_html_file}"
  validate_post_payload "${payload_html_file}" "${dry_run}"
  build_payload "${title}" "${labels}" "${payload_html_file}" "${payload_json_file}"

  if [[ "${dry_run}" == "true" ]]; then
    cat "${payload_json_file}"
    return 0
  fi

  if [[ -z "${blog_id}" || -z "${client_id}" || -z "${client_secret}" || -z "${refresh_token}" ]]; then
    log_error "BLOGGER_BLOG_ID, BLOGGER_CLIENT_ID, BLOGGER_CLIENT_SECRET, and BLOGGER_REFRESH_TOKEN must be set."
    return 2
  fi

  local access_token
  access_token="$(
    exchange_refresh_token \
      "${token_url}" "${client_id}" "${client_secret}" "${refresh_token}"
  )"

  local matches
  matches="$(
    scan_posts_by_title "${api_base_url}" "${blog_id}" "${access_token}" "${title}"
  )"

  local plan
  plan="$(evaluate_post_matches "${title}" "${matches}")"
  local write_action=""
  local existing_id=""
  IFS=$'\t' read -r write_action existing_id <<<"${plan}"

  if [[ "${preflight}" == "true" ]]; then
    if [[ "${write_action}" == "PATCH" ]]; then
      printf "Preflight OK: will update existing Draft Post id=%s title='%s'\n" \
        "${existing_id}" "${title}"
    else
      printf "Preflight OK: will create new Draft Post title='%s'\n" "${title}"
    fi
    return 0
  fi

  upsert_draft_post \
    "${api_base_url}" "${blog_id}" "${access_token}" "${title}" \
    "${payload_json_file}" "${existing_id}"
}

main "$@"
