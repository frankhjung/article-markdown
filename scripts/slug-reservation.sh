#!/usr/bin/env bash
# Validate and manage article slug reservations across local and remote tags.
#
# Subcommands:
#   check <slug>   Inspect local and origin archive tags in read-only mode.
#   assert <slug>  Fail if slug is invalid, reserved, or origin is unreachable
#                  (unless --allow-offline is supplied).
#   record <slug>  Verify availability fail-closed and create local annotated
#                  archive/<slug> and optional archive/<slug>-assets tags.

set -Eeuo pipefail
shopt -s inherit_errexit
IFS=$'\n\t'

# Print CLI usage instructions to stdout.
usage() {
  cat <<'EOF'
Usage:
  slug-reservation.sh check [--repo <dir>] [--allow-offline] <slug>
  slug-reservation.sh assert [--repo <dir>] [--allow-offline] <slug>
  slug-reservation.sh record [--repo <dir>] <slug>

Commands:
  check    Print reservation status from local tags and origin tags.
  assert   Fail if slug is invalid, reserved, or origin is unreachable.
  record   Create local archive reservation tags for archival workflows.

Options:
  --repo <dir>       Git working tree (default: current directory)
  --allow-offline    Allow origin query failure for check/assert only
  -h, --help         Show help
EOF
}

# Print an error message to stderr.
log_error() {
  printf 'Error: %s\n' "$1" >&2
}

# Print a warning message to stderr.
log_warn() {
  printf 'Warning: %s\n' "$1" >&2
}

# Ensure required CLI utilities are installed before running git operations.
require_tools() {
  local tool
  for tool in git sed; do
    if ! command -v "${tool}" >/dev/null 2>&1; then
      log_error "Required tool '${tool}' is not installed."
      return 2
    fi
  done
}

# Verify that the target directory is inside a valid Git repository.
# Inputs: $1=repo_dir
require_git_repo() {
  local -r repo_dir="$1"
  if ! git -C "${repo_dir}" rev-parse --git-dir >/dev/null 2>&1; then
    log_error "Not a git repository: ${repo_dir}"
    return 2
  fi
}

# Enforce single-segment lowercase kebab-case slug and forbid '-assets' suffix.
# Inputs: $1=slug
validate_slug() {
  local -r slug="$1"
  if [[ ! "${slug}" =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]]; then
    log_error "Invalid slug '${slug}': must match ^[a-z0-9]+(-[a-z0-9]+)*$"
    return 1
  fi
  if [[ "${slug}" == *-assets ]]; then
    log_error "Invalid slug '${slug}': slugs ending in '-assets' are forbidden."
    return 1
  fi
}

# Print the canonical local reservation tag refs for a given slug.
# Inputs: $1=slug; Outputs: one full ref path per line on stdout.
local_tag_ref() {
  local -r slug="$1"
  printf 'refs/tags/archive/%s\nrefs/tags/archive/%s-assets\n' "${slug}" "${slug}"
}

# Check local tag refs for archive/<slug> and archive/<slug>-assets.
# Inputs: $1=repo_dir, $2=slug
# Outputs: line 1 is 'true'|'false'; remaining lines are matching refs.
check_local_reservation() {
  local -r repo_dir="$1"
  local -r slug="$2"
  local local_matches=()
  local ref
  while IFS= read -r ref; do
    [[ -n "${ref}" ]] || continue
    if git -C "${repo_dir}" show-ref --verify --quiet "${ref}"; then
      local_matches+=("${ref}")
    fi
  done < <(local_tag_ref "${slug}")

  if ((${#local_matches[@]} > 0)); then
    printf 'true\n'
    printf '%s\n' "${local_matches[@]}"
  else
    printf 'false\n'
  fi
}

# Query origin for matching archive/<slug> or archive/<slug>-assets tags.
# Inputs: $1=repo_dir, $2=slug
# Outputs: matching ls-remote lines on stdout; returns non-zero if unreachable.
query_remote_tags() {
  local -r repo_dir="$1"
  local -r slug="$2"
  local output
  if ! output="$(
    git -C "${repo_dir}" ls-remote --tags origin \
      "refs/tags/archive/${slug}" \
      "refs/tags/archive/${slug}-assets" 2>/dev/null
  )"; then
    return 1
  fi
  printf '%s' "${output}"
}

# Format and print the key-value reservation report for the 'check' subcommand.
# Inputs: slug, local_reserved, remote_state, remote_reserved, local_refs,
#         remote_refs.
emit_check_report() {
  local -r slug="$1"
  local -r local_reserved="$2"
  local -r remote_state="$3"
  local -r remote_reserved="$4"
  local -r local_refs="$5"
  local -r remote_refs="$6"

  printf 'slug=%s\n' "${slug}"
  printf 'local_reserved=%s\n' "${local_reserved}"
  printf 'remote_state=%s\n' "${remote_state}"
  if [[ "${remote_state}" == "reachable" ]]; then
    printf 'remote_reserved=%s\n' "${remote_reserved}"
  fi

  if [[ -n "${local_refs}" ]]; then
    while IFS= read -r ref; do
      [[ -n "${ref}" ]] || continue
      printf 'local_ref=%s\n' "${ref}"
    done <<<"${local_refs}"
  fi

  if [[ -n "${remote_refs}" ]]; then
    while IFS= read -r line; do
      [[ -n "${line}" ]] || continue
      printf 'remote_ref=%s\n' "${line}"
    done <<<"${remote_refs}"
  fi
}

# Inspect local and origin reservation tags without failing on collisions.
# Fails only if origin is unreachable and allow_offline is not 'true'.
command_check() {
  local -r repo_dir="$1"
  local -r allow_offline="$2"
  local -r slug="$3"
  local local_check
  local local_reserved
  local local_refs=""
  local remote_state="reachable"
  local remote_reserved="false"
  local remote_refs=""

  local_check="$(check_local_reservation "${repo_dir}" "${slug}")"
  local_reserved="$(printf '%s\n' "${local_check}" | sed -n '1p')"
  local_refs="$(printf '%s\n' "${local_check}" | sed -n '2,$p')"

  if remote_refs="$(query_remote_tags "${repo_dir}" "${slug}")"; then
    if [[ -n "${remote_refs}" ]]; then
      remote_reserved="true"
    fi
  else
    remote_state="unreachable"
    if [[ "${allow_offline}" != "true" ]]; then
      log_error "Unable to query origin tags for slug '${slug}'."
      return 1
    fi
    log_warn \
      "Unable to query origin tags for slug '${slug}' (offline mode enabled)."
  fi

  emit_check_report \
    "${slug}" \
    "${local_reserved}" \
    "${remote_state}" \
    "${remote_reserved}" \
    "${local_refs}" \
    "${remote_refs}"
}

# Assert that slug has no local or origin archive reservation tags.
# Fails closed when origin is unreachable unless allow_offline is 'true'.
command_assert() {
  local -r repo_dir="$1"
  local -r allow_offline="$2"
  local -r slug="$3"
  local local_check
  local local_reserved
  local local_refs=""
  local remote_refs=""

  local_check="$(check_local_reservation "${repo_dir}" "${slug}")"
  local_reserved="$(printf '%s\n' "${local_check}" | sed -n '1p')"
  local_refs="$(printf '%s\n' "${local_check}" | sed -n '2,$p')"

  if [[ "${local_reserved}" == "true" ]]; then
    log_error "Slug '${slug}' is reserved locally:"
    printf '%s\n' "${local_refs}" >&2
    return 1
  fi

  if remote_refs="$(query_remote_tags "${repo_dir}" "${slug}")"; then
    if [[ -n "${remote_refs}" ]]; then
      log_error "Slug '${slug}' is reserved on origin:"
      printf '%s\n' "${remote_refs}" >&2
      return 1
    fi
  else
    if [[ "${allow_offline}" == "true" ]]; then
      log_warn \
        "Unable to query origin tags for slug '${slug}' (offline mode enabled)."
    else
      log_error "Unable to query origin tags for slug '${slug}'."
      return 1
    fi
  fi
}

# Check whether origin/blog-assets contains a directory for the given slug.
# Leaves FETCH_HEAD pointing at origin/blog-assets when the branch exists.
# Returns: 0 if slug directory exists, 1 if branch or directory is absent,
#          2 on remote query or fetch failure.
blog_assets_has_slug() {
  local -r repo_dir="$1"
  local -r slug="$2"
  local rc=0

  if git -C "${repo_dir}" ls-remote --exit-code --heads origin blog-assets \
    >/dev/null 2>&1; then
    rc=0
  else
    rc=$?
    # git ls-remote --exit-code returns 2 when no matching ref exists.
    if ((rc == 2)); then
      return 1
    fi
    log_error "Unable to query origin/blog-assets."
    return 2
  fi

  if ! git -C "${repo_dir}" fetch --quiet --depth=1 origin blog-assets; then
    log_error "Unable to fetch origin/blog-assets."
    return 2
  fi
  [[ -n "$(git -C "${repo_dir}" ls-tree --name-only FETCH_HEAD -- "${slug}")" ]]
}

# Create annotated local archive tags and print created full tag refs to stdout.
# Checks origin/blog-assets before creating tags so remote failures never leave
# partial local tags behind.
create_archive_tags() {
  local -r repo_dir="$1"
  local -r slug="$2"
  local created_refs=()
  local tag_ref
  local assets_tag_ref
  local has_assets="false"
  local assets_rc=0

  if blog_assets_has_slug "${repo_dir}" "${slug}"; then
    has_assets="true"
  else
    assets_rc=$?
    if ((assets_rc > 1)); then
      return "${assets_rc}"
    fi
  fi

  tag_ref="archive/${slug}"
  git -C "${repo_dir}" tag -a "${tag_ref}" -m "archive: ${slug}"
  created_refs+=("refs/tags/${tag_ref}")

  assets_tag_ref="archive/${slug}-assets"
  if [[ "${has_assets}" == "true" ]]; then
    git -C "${repo_dir}" tag -a "${assets_tag_ref}" FETCH_HEAD \
      -m "archive: ${slug} blog-assets"
    created_refs+=("refs/tags/${assets_tag_ref}")
  else
    log_warn \
      "No '${slug}/' path found on origin/blog-assets; skipping ${assets_tag_ref}."
  fi

  printf '%s\n' "${created_refs[@]}"
}

# Enforce fail-closed reservation checks and create local archive tags.
# Inputs: $1=repo_dir, $2=slug
command_record() {
  local -r repo_dir="$1"
  local -r slug="$2"
  command_assert "${repo_dir}" "false" "${slug}"
  create_archive_tags "${repo_dir}" "${slug}"
}

# Parse CLI arguments, validate tools/slug/repo, and dispatch subcommand.
main() {
  local command=""
  local repo_dir="."
  local allow_offline="false"
  local slug=""

  if (($# == 0)); then
    usage >&2
    return 2
  fi

  command="$1"
  shift

  case "${command}" in
    check | assert | record) ;;
    -h | --help)
      usage
      return 0
      ;;
    *)
      log_error "Unknown command: ${command}"
      usage >&2
      return 2
      ;;
  esac

  while (($# > 0)); do
    case "$1" in
      --repo)
        [[ $# -ge 2 ]] || {
          log_error "--repo requires a value."
          return 2
        }
        repo_dir="$2"
        shift 2
        ;;
      --allow-offline)
        if [[ "${command}" == "record" ]]; then
          log_error "--allow-offline is not supported for 'record'."
          return 2
        fi
        allow_offline="true"
        shift
        ;;
      -h | --help)
        usage
        return 0
        ;;
      --*)
        log_error "Unknown option: $1"
        usage >&2
        return 2
        ;;
      *)
        if [[ -n "${slug}" ]]; then
          log_error "Unexpected extra argument: $1"
          usage >&2
          return 2
        fi
        slug="$1"
        shift
        ;;
    esac
  done

  if [[ -z "${slug}" ]]; then
    log_error "Missing slug argument."
    usage >&2
    return 2
  fi

  require_tools
  validate_slug "${slug}"
  require_git_repo "${repo_dir}"

  case "${command}" in
    check)
      command_check "${repo_dir}" "${allow_offline}" "${slug}"
      ;;
    assert)
      command_assert "${repo_dir}" "${allow_offline}" "${slug}"
      ;;
    record)
      command_record "${repo_dir}" "${slug}"
      ;;
  esac
}

main "$@"
