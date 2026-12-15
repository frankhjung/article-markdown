#!/usr/bin/env bash
# Publish staged article images to the orphan blog-assets Git branch.
#
# Replaces <article>/images/ atomically on the target branch when staged image
# files exist, skips committing when unchanged, and fails closed on empty
# image directories, invalid slugs, unreachable remotes, or non-fast-forward
# pushes.

set -Eeuo pipefail
shopt -s inherit_errexit
IFS=$'\n\t'

readonly DEFAULT_REMOTE="origin"
readonly DEFAULT_BRANCH="blog-assets"
readonly DEFAULT_GIT_NAME="github-actions[bot]"
readonly DEFAULT_GIT_EMAIL="41898282+github-actions[bot]@users.noreply.github.com"

# Print CLI usage instructions to stdout.
usage() {
  cat <<'EOF'
Usage: publish-assets.sh --repo <dir> --article <slug> --images-dir <dir> [OPTIONS]

Required options:
  --repo <dir>         Checked-out Git repository workspace for asset commits
  --article <slug>     Article slug (lowercase kebab-case, not ending in -assets)
  --images-dir <dir>   Directory containing >= 1 staged regular image file

Other options:
  --remote <name>      Git remote name (default: origin)
  --branch <name>      Target orphan asset branch (default: blog-assets)
  --git-name <name>    Commit author name (default: github-actions[bot])
  --git-email <email>  Commit author email
  -h, --help           Show this help message and exit
EOF
}

# Print an error message to stderr.
log_error() {
  printf 'Error: %s\n' "$1" >&2
}

# Validate required external tools are installed.
require_tools() {
  local tool
  for tool in git find cp rm mkdir; do
    if ! command -v "${tool}" >/dev/null 2>&1; then
      log_error "Required tool '${tool}' is not installed."
      return 2
    fi
  done
}

# Validate slug matches canonical lowercase kebab-case and excludes '-assets'.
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

# Validate repository directory and non-empty staged images directory.
validate_paths() {
  local -r repo_dir="$1"
  local -r images_dir="$2"
  local first_image=""

  if ! git -C "${repo_dir}" rev-parse --git-dir >/dev/null 2>&1; then
    log_error "Not a git repository: ${repo_dir}"
    return 1
  fi
  if [[ ! -d "${images_dir}" ]]; then
    log_error "Images directory not found: ${images_dir}"
    return 1
  fi
  first_image="$(find "${images_dir}" -maxdepth 1 -type f -print -quit)"
  if [[ -z "${first_image}" ]]; then
    log_error "Images directory contains no regular files: ${images_dir}"
    return 1
  fi
}

# Check out existing remote asset branch or initialise an orphan branch.
checkout_asset_branch() {
  local -r repo_dir="$1"
  local -r remote="$2"
  local -r branch="$3"
  local rc=0

  git -C "${repo_dir}" ls-remote --exit-code --heads \
    "${remote}" "${branch}" >/dev/null 2>&1 || rc=$?

  if ((rc == 0)); then
    git -C "${repo_dir}" fetch --depth=1 "${remote}" "${branch}"
    git -C "${repo_dir}" checkout -B "${branch}" FETCH_HEAD
  elif ((rc == 2)); then
    git -C "${repo_dir}" checkout --orphan "${branch}"
    git -C "${repo_dir}" rm -rf . >/dev/null 2>&1 || true
    git -C "${repo_dir}" clean -fd
  else
    log_error "Unable to query remote '${remote}' for branch '${branch}'."
    return 1
  fi
}

# Replace article image directory, commit when changed, and push without --force.
sync_and_push_assets() {
  local -r repo_dir="$1"
  local -r article="$2"
  local -r images_dir="$3"
  local -r remote="$4"
  local -r branch="$5"
  local -r git_name="$6"
  local -r git_email="$7"
  local -r article_rel="${article}/images"
  local -r target_dir="${repo_dir}/${article_rel}"

  git -C "${repo_dir}" config user.name "${git_name}"
  git -C "${repo_dir}" config user.email "${git_email}"

  checkout_asset_branch "${repo_dir}" "${remote}" "${branch}"

  rm -rf "${target_dir}"
  mkdir -p "${target_dir}"
  cp -a "${images_dir}/." "${target_dir}/"

  git -C "${repo_dir}" add -A -- "${article_rel}"
  if ! git -C "${repo_dir}" diff --cached --quiet; then
    git -C "${repo_dir}" commit -m "assets: publish ${article} images"
    git -C "${repo_dir}" push "${remote}" "${branch}"
  else
    printf 'No asset changes for %s\n' "${article}"
  fi
}

main() {
  local repo_dir=""
  local article=""
  local images_dir=""
  local remote="${DEFAULT_REMOTE}"
  local branch="${DEFAULT_BRANCH}"
  local git_name="${DEFAULT_GIT_NAME}"
  local git_email="${DEFAULT_GIT_EMAIL}"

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
      --article)
        [[ $# -ge 2 ]] || {
          log_error "--article requires a value."
          return 2
        }
        article="$2"
        shift 2
        ;;
      --images-dir)
        [[ $# -ge 2 ]] || {
          log_error "--images-dir requires a value."
          return 2
        }
        images_dir="$2"
        shift 2
        ;;
      --remote)
        [[ $# -ge 2 ]] || {
          log_error "--remote requires a value."
          return 2
        }
        remote="$2"
        shift 2
        ;;
      --branch)
        [[ $# -ge 2 ]] || {
          log_error "--branch requires a value."
          return 2
        }
        branch="$2"
        shift 2
        ;;
      --git-name)
        [[ $# -ge 2 ]] || {
          log_error "--git-name requires a value."
          return 2
        }
        git_name="$2"
        shift 2
        ;;
      --git-email)
        [[ $# -ge 2 ]] || {
          log_error "--git-email requires a value."
          return 2
        }
        git_email="$2"
        shift 2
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

  if [[ -z "${repo_dir}" || -z "${article}" || -z "${images_dir}" ]]; then
    log_error "--repo, --article, and --images-dir are required."
    return 2
  fi

  require_tools
  validate_slug "${article}"
  validate_paths "${repo_dir}" "${images_dir}"
  sync_and_push_assets \
    "${repo_dir}" "${article}" "${images_dir}" \
    "${remote}" "${branch}" "${git_name}" "${git_email}"
}

main "$@"
