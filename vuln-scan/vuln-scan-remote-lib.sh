#!/usr/bin/env bash
# Shared helpers for vuln-scan remote apply (safe under set -euo pipefail).

# Mixed stdout from open_remote_pr may include git push lines; pick the PR_URL marker.
# grep exits 1 when no match — must not abort callers using set -e.
extract_pr_url_line_from_capture() {
  local out="${1:-}"
  [[ -z "$out" ]] && return 0
  printf '%s\n' "$out" | grep -E '^PR_URL:' | tail -1 || true
}

# Classify open PRs on bump_branch: create | reuse:<pr_url> | fail:unrelated_open_pr
# Requires jq. vuln_title matches gate N1 / open_remote_pr.
classify_vuln_branch_pr_plan() {
  local bump_branch="$1"
  local vuln_title="$2"
  local json="${3:-[]}"
  local line title url unrelated=0 vuln_url=""

  while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    title="$(jq -r '.title' <<< "$line")"
    url="$(jq -r '.url' <<< "$line")"
    if [[ "$title" == "$vuln_title" ]]; then
      vuln_url="$url"
    else
      unrelated=1
    fi
  done < <(jq -c --arg head "$bump_branch" '.[] | select(.headRefName == $head)' <<< "$json" 2>/dev/null || true)

  if [[ "$unrelated" -eq 1 ]]; then
    printf 'fail:unrelated_open_pr\n'
    return 0
  fi
  if [[ -n "$vuln_url" ]]; then
    printf 'reuse:%s\n' "$vuln_url"
    return 0
  fi
  printf 'create\n'
}

# Push vuln-fix branch: normal push; on non-fast-forward, fetch and --force-with-lease.
push_vuln_fix_branch() {
  local repo_dir="$1"
  local bump_branch="$2"
  local push_err=""

  git -C "$repo_dir" fetch origin "$bump_branch" 2>/dev/null || true
  if push_err="$(git -C "$repo_dir" push -u origin "$bump_branch" 2>&1)"; then
    return 0
  fi
  if ! grep -qiE 'non-fast-forward|rejected|fetch first' <<< "$push_err"; then
    printf '%s' "$push_err" >&2
    return 1
  fi
  git -C "$repo_dir" fetch origin "$bump_branch" --quiet || true
  if push_err="$(git -C "$repo_dir" push --force-with-lease -u origin "$bump_branch" 2>&1)"; then
    return 0
  fi
  printf '%s' "$push_err" >&2
  return 1
}