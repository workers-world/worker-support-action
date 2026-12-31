#!/usr/bin/env bash
# Shared helpers for vuln-scan remote apply (safe under set -euo pipefail).

# Mixed stdout from open_remote_pr may include git push lines; pick the PR_URL marker.
# grep exits 1 when no match — must not abort callers using set -e.
extract_pr_url_line_from_capture() {
  local out="${1:-}"
  [[ -z "$out" ]] && return 0
  printf '%s\n' "$out" | grep -E '^PR_URL:' | tail -1 || true
}