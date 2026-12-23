# Shared parsers for org list files: <object>.allowlist / <object>.exclude
# Sourced by bump / vuln-scan scripts. Requires bash (macOS 3.2 OK).
# Prints one name per line (first token; # comments and blanks ignored).
list_file_names() {
  local file="$1"
  [[ -f "$file" ]] || return 0
  grep -v '^[[:space:]]*#' "$file" | grep -v '^[[:space:]]*$' | awk '{print $1}' || true
}

# Load names from FILE into bash array named $2.
load_name_array() {
  local file="$1"
  local var="$2"
  local n
  eval "$var=()"
  while IFS= read -r n; do
    [[ -n "$n" ]] || continue
    eval "$var+=(\"\$n\")"
  done < <(list_file_names "$file")
}

# Default: $REPO_ROOT/repos.exclude → REPOS_EXCLUDE array.
# Override path with REPOS_EXCLUDE_FILE.
load_repos_exclude() {
  local root="${1:-${REPO_ROOT:-.}}"
  REPOS_EXCLUDE_FILE="${REPOS_EXCLUDE_FILE:-$root/repos.exclude}"
  if [[ ! -f "$REPOS_EXCLUDE_FILE" ]]; then
    echo "缺少 repos.exclude: $REPOS_EXCLUDE_FILE" >&2
    return 1
  fi
  load_name_array "$REPOS_EXCLUDE_FILE" REPOS_EXCLUDE
}

name_in_list() {
  local name="$1"
  local e
  for e in "${REPOS_EXCLUDE[@]+"${REPOS_EXCLUDE[@]}"}"; do
    [[ "$name" == "$e" ]] && return 0
  done
  return 1
}
