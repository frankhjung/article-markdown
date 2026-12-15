#!/usr/bin/env bash
# Publish an HTML Article to Blogger via Google Blogger API v3.
#
# CLI facade for staged publisher modules:
#   - scripts/blogger/payload.sh: pure payload extraction/validation/building
#   - scripts/blogger/plan.sh: pure publish-plan decisions
#   - scripts/blogger/client.sh: effectful OAuth/Blogger HTTP operations

set -Eeuo pipefail
shopt -s inherit_errexit
IFS=$'\n\t'

readonly DEFAULT_API_BASE_URL="https://www.googleapis.com/blogger/v3"
readonly DEFAULT_TOKEN_URL="https://oauth2.googleapis.com/token"
readonly MAX_PAYLOAD_BYTES=1000000
# Read by sourced scripts/blogger/client.sh.
# shellcheck disable=SC2034
readonly MAX_RETRIES=3

WORK_DIR=""
SCRIPT_DIR="$(CDPATH="" cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
readonly SCRIPT_DIR

# shellcheck disable=SC1091
source "${SCRIPT_DIR}/blogger/payload.sh"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/blogger/plan.sh"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/blogger/client.sh"

# Remove temporary workspace on script exit.
cleanup() {
  if [[ -n "${WORK_DIR}" && -d "${WORK_DIR}" ]]; then
    rm -rf "${WORK_DIR}"
  fi
}
trap cleanup EXIT INT TERM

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

# Ensure required CLI utilities are available.
require_tools() {
  local tool
  for tool in awk sed grep tr head curl jq wc mktemp; do
    if ! command -v "${tool}" >/dev/null 2>&1; then
      log_error "Required tool '${tool}' is not installed."
      return 1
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
  blogger_payload_extract_post_payload "${source_file}" "${payload_html_file}"
  blogger_payload_validate_post_payload \
    "${payload_html_file}" "${dry_run}" "${MAX_PAYLOAD_BYTES}"
  blogger_payload_build_json \
    "${title}" "${labels}" "${payload_html_file}" "${payload_json_file}"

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
    blogger_client_exchange_refresh_token \
      "${token_url}" "${client_id}" "${client_secret}" "${refresh_token}" \
      "${WORK_DIR}"
  )"

  local matches_json
  matches_json="$(
    blogger_client_scan_posts_by_title_json \
      "${api_base_url}" "${blog_id}" "${access_token}" "${title}" "${WORK_DIR}"
  )"

  local publish_plan
  publish_plan="$(blogger_plan_from_matches_json "${title}" "${matches_json}")"
  local write_action
  local existing_id
  local reason
  write_action="$(jq -r '.action // "abort"' <<<"${publish_plan}")"
  existing_id="$(jq -r '.post_id // empty' <<<"${publish_plan}")"
  reason="$(jq -r '.reason // "Unknown planning failure."' <<<"${publish_plan}")"

  case "${write_action}" in
    abort)
      log_error "${reason}"
      return 1
      ;;
    update)
      if [[ -z "${existing_id}" ]]; then
        log_error "Publish plan requested update without post_id."
        return 1
      fi
      if [[ "${preflight}" == "true" ]]; then
        printf "Preflight OK: will update existing Draft Post id=%s title='%s'\n" \
          "${existing_id}" "${title}"
        return 0
      fi
      ;;
    create)
      existing_id=""
      if [[ "${preflight}" == "true" ]]; then
        printf "Preflight OK: will create new Draft Post title='%s'\n" "${title}"
        return 0
      fi
      ;;
    *)
      log_error "Unknown publish plan action: ${write_action}"
      return 1
      ;;
  esac

  blogger_client_upsert_draft_post \
    "${api_base_url}" "${blog_id}" "${access_token}" "${title}" \
    "${payload_json_file}" "${existing_id}" "${WORK_DIR}"
}

main "$@"
