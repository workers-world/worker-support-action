#!/usr/bin/env bash
# Config-sync helpers: resolve template/bundle roots, gate 1 (template sources
# latest), gate 2 (per-file template-ahead vs worker-ahead). Sourced by check /
# apply scripts. Not executed standalone.
# shellcheck shell=bash

config_sync_resolve_paths() {
  local templates_root="${TEMPLATES_ROOT:-}"
  if [[ -z "$templates_root" ]]; then
    echo "TEMPLATES_ROOT unset" >&2
    return 1
  fi
  TEMPLATES_ROOT="$templates_root"
  TPL="${TPL:-$TEMPLATES_ROOT/worker}"
  if [[ -z "${WORKER_ACTIONS_ROOT:-}" ]]; then
    WORKER_ACTIONS_ROOT="$(cd "$TEMPLATES_ROOT/.." && pwd)/worker-actions"
  fi
  if [[ -z "${CLOUDFLARE_WORK_ROOT:-}" ]]; then
    CLOUDFLARE_WORK_ROOT="$(cd "$TEMPLATES_ROOT/.." && pwd)"
  fi
  export TEMPLATES_ROOT TPL WORKER_ACTIONS_ROOT CLOUDFLARE_WORK_ROOT
}

# Highest published actions/v* tag in the worker-actions checkout (needs tags).
config_sync_highest_actions_tag() {
  local wa="${1:-$WORKER_ACTIONS_ROOT}"
  git -C "$wa" tag -l 'actions/v*' 2>/dev/null \
    | sed '/^$/d' \
    | sort -V \
    | tail -1
}

config_sync_manifest_current() {
  local wa="${1:-$WORKER_ACTIONS_ROOT}"
  local text=""
  if text="$(git -C "$wa" show origin/master:manifest/actions-bundle.yaml 2>/dev/null)"; then
    :
  elif [[ -f "$wa/manifest/actions-bundle.yaml" ]]; then
    text="$(cat "$wa/manifest/actions-bundle.yaml")"
  else
    return 1
  fi
  printf '%s\n' "$text" | sed -n 's/^[[:space:]]*current:[[:space:]]*//p' | head -1
}

# Probe: python can load ci/sync templates from tag tree or checkout files.
config_sync_probe_github_bundle() {
  local py="${TEMPLATES_ROOT}/github/sync-worker-github-configs.py"
  local wa="${WORKER_ACTIONS_ROOT}"
  local tag=""
  if [[ ! -f "$py" ]]; then
    echo "INCOMPLETE: missing $py" >&2
    return 1
  fi
  if [[ ! -d "$wa" ]]; then
    echo "INCOMPLETE: missing worker-actions checkout at $wa" >&2
    return 1
  fi
  tag="$(config_sync_manifest_current "$wa" || true)"
  if [[ -n "$tag" ]] && git -C "$wa" show "${tag}:templates/ci-release-pr.yml" >/dev/null 2>&1 \
    && git -C "$wa" show "${tag}:templates/sync-default-branch.yml" >/dev/null 2>&1; then
    return 0
  fi
  if [[ -f "$wa/templates/ci-release-pr.yml" && -f "$wa/templates/sync-default-branch.yml" ]]; then
    return 0
  fi
  echo "INCOMPLETE: missing bundle templates (WORKER_ACTIONS=$wa tag=${tag:-none})" >&2
  return 1
}

# Gate 1: biome templates present; worker-actions bundle loadable; manifest.current
# equals highest published actions/v* (otherwise .github PRs would pin backwards).
config_sync_gate1() {
  local missing=0
  if [[ -d "${WORKER_ACTIONS_ROOT:-}/.git" ]] || [[ -f "${WORKER_ACTIONS_ROOT:-}/.git" ]]; then
    git -C "$WORKER_ACTIONS_ROOT" fetch --tags origin master >/dev/null 2>&1 || true
  fi
  if [[ ! -f "$TPL/biome-shared.json" || ! -f "$TPL/biome.json" || ! -f "$TPL/.npmrc" ]]; then
    echo "INCOMPLETE: missing canonical templates under $TPL (need biome-shared.json biome.json .npmrc)" >&2
    missing=1
  fi
  if ! config_sync_probe_github_bundle; then
    missing=1
  fi
  local current highest
  current="$(config_sync_manifest_current || true)"
  highest="$(config_sync_highest_actions_tag || true)"
  if [[ -z "$current" ]]; then
    echo "INCOMPLETE: worker-actions manifest.current unavailable" >&2
    missing=1
  elif [[ -z "$highest" ]]; then
    echo "INCOMPLETE: no actions/v* tags in $WORKER_ACTIONS_ROOT (fetch tags)" >&2
    missing=1
  elif [[ "$current" != "$highest" ]]; then
    echo "INCOMPLETE: manifest.current=${current} != highest tag=${highest} (refuse stale bundle PRs)" >&2
    missing=1
  fi
  [[ "$missing" -eq 0 ]]
}

# Parse the highest @actions/vX.Y.Z pin in a workflow file. Empty if none.
config_sync_highest_pin_in_file() {
  local file="$1"
  [[ -f "$file" ]] || return 0
  grep -oE '@actions/v[0-9]+\.[0-9]+\.[0-9]+' "$file" 2>/dev/null \
    | sed 's/^@actions\/v//' \
    | sort -V \
    | tail -1
}

config_sync_pin_version() {
  # actions/v0.2.85 or 0.2.85 → 0.2.85
  local raw="${1:-}"
  raw="${raw#actions/v}"
  raw="${raw#v}"
  printf '%s\n' "$raw"
}

# Return 0 if a > b (semver x.y.z). Empty never greater.
config_sync_semver_gt() {
  local a="$1" b="$2"
  [[ -n "$a" && -n "$b" && "$a" != "$b" ]] || return 1
  [[ "$(printf '%s\n' "$a" "$b" | sort -V | tail -1)" == "$a" ]]
}

config_sync_realpath() {
  python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$1"
}

config_sync_git_toplevel() {
  local path="$1"
  local dir="$path"
  [[ -d "$dir" ]] || dir="$(dirname "$path")"
  local top
  top="$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null)" || return 1
  config_sync_realpath "$top"
}

config_sync_relpath() {
  local repo="$1" file="$2"
  python3 -c 'import os,sys; print(os.path.relpath(os.path.realpath(sys.argv[1]), os.path.realpath(sys.argv[2])))' "$file" "$repo"
}

# Last commit unix time for a path. Empty if unknown (shallow / untracked).
config_sync_path_commit_ts() {
  local repo="$1" rel="$2"
  git -C "$repo" log -1 --format=%ct -- "$rel" 2>/dev/null || true
}

# Timestamp of a path as of a git ref (tag or HEAD). Empty if unknown.
config_sync_ref_path_commit_ts() {
  local repo="$1" ref="$2" rel="$3"
  git -C "$repo" log -1 --format=%ct "$ref" -- "$rel" 2>/dev/null || true
}

# Gate 2 for a drifted .github workflow. worker_file is the pre-sync content.
# template_rel is path inside worker-actions (e.g. templates/ci-release-pr.yml).
config_sync_gate2_github() {
  local worker_file="$1"
  local template_rel="$2"
  local wa="${WORKER_ACTIONS_ROOT}"
  local tag="${CONFIG_SYNC_TEMPLATE_PIN:-}"

  if [[ ! -f "$worker_file" ]]; then
    echo "ADD"
    return 0
  fi

  local worker_pin template_pin
  worker_pin="$(config_sync_highest_pin_in_file "$worker_file")"
  template_pin="$(config_sync_pin_version "$tag")"
  if config_sync_semver_gt "$worker_pin" "$template_pin"; then
    echo "WORKER_AHEAD"
    return 1
  fi
  if [[ -n "$worker_pin" && -n "$template_pin" ]] && config_sync_semver_gt "$template_pin" "$worker_pin"; then
    echo "TEMPLATE_AHEAD"
    return 0
  fi

  local worker_repo worker_rel worker_ts template_ts
  worker_repo="$(config_sync_git_toplevel "$worker_file" || true)"
  if [[ -z "$worker_repo" || ! -d "$wa" ]]; then
    echo "UNKNOWN"
    return 1
  fi
  worker_rel="$(config_sync_relpath "$worker_repo" "$worker_file")"
  worker_ts="$(config_sync_path_commit_ts "$worker_repo" "$worker_rel")"
  if [[ -n "$tag" ]]; then
    template_ts="$(config_sync_ref_path_commit_ts "$wa" "$tag" "$template_rel")"
  else
    template_ts="$(config_sync_path_commit_ts "$wa" "$template_rel")"
  fi
  if [[ -z "$worker_ts" || -z "$template_ts" ]]; then
    echo "UNKNOWN"
    return 1
  fi
  if [[ "$template_ts" -gt "$worker_ts" ]]; then
    echo "TEMPLATE_AHEAD"
    return 0
  fi
  echo "WORKER_AHEAD"
  return 1
}

# Gate 2 for a drifted file.
# Prints one of: SAME | ADD | TEMPLATE_AHEAD | WORKER_AHEAD | UNKNOWN
# and returns 0 when the file MAY be written (SAME still returns 0 but caller skips).
config_sync_gate2_file() {
  local worker_file="$1"
  local template_file="$2"
  local kind="${3:-generic}" # github | biome | generic

  if [[ ! -f "$worker_file" ]]; then
    echo "ADD"
    return 0
  fi
  if [[ -f "$template_file" ]] && cmp -s "$worker_file" "$template_file"; then
    echo "SAME"
    return 0
  fi

  if [[ "$kind" == "github" ]]; then
    local worker_pin template_pin
    worker_pin="$(config_sync_highest_pin_in_file "$worker_file")"
    template_pin="$(config_sync_pin_version "${CONFIG_SYNC_TEMPLATE_PIN:-}")"
    if [[ -z "$template_pin" ]]; then
      template_pin="$(config_sync_highest_pin_in_file "$template_file")"
    fi
    if config_sync_semver_gt "$worker_pin" "$template_pin"; then
      echo "WORKER_AHEAD"
      return 1
    fi
    if [[ -n "$worker_pin" && -n "$template_pin" ]] && config_sync_semver_gt "$template_pin" "$worker_pin"; then
      echo "TEMPLATE_AHEAD"
      return 0
    fi
    # pins equal (or missing): fall through to timestamp
  fi

  local worker_repo template_repo worker_rel template_rel worker_ts template_ts
  worker_repo="$(config_sync_git_toplevel "$worker_file" || true)"
  template_repo="$(config_sync_git_toplevel "$template_file" || true)"
  if [[ -z "$worker_repo" || -z "$template_repo" ]]; then
    echo "UNKNOWN"
    return 1
  fi
  worker_rel="$(config_sync_relpath "$worker_repo" "$worker_file")"
  template_rel="$(config_sync_relpath "$template_repo" "$template_file")"
  worker_ts="$(config_sync_path_commit_ts "$worker_repo" "$worker_rel")"
  template_ts="$(config_sync_path_commit_ts "$template_repo" "$template_rel")"
  if [[ -z "$worker_ts" || -z "$template_ts" ]]; then
    echo "UNKNOWN"
    return 1
  fi
  if [[ "$template_ts" -gt "$worker_ts" ]]; then
    echo "TEMPLATE_AHEAD"
    return 0
  fi
  echo "WORKER_AHEAD"
  return 1
}

# .npmrc: only missing registry lines; additive, not a full overwrite.
config_sync_npmrc_needs_append() {
  local file="$1"
  [[ -f "$file" ]] || return 1
  if ! grep -qF '@workers-world:registry=https://npm.pkg.github.com' "$file" \
    || ! grep -qF '//npm.pkg.github.com/:_authToken=${NODE_AUTH_TOKEN}' "$file"; then
    return 0
  fi
  return 1
}

config_sync_append_npmrc() {
  local file="$1"
  cat "$TPL/.npmrc" >> "$file"
}
