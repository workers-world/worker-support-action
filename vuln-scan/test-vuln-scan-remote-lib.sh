#!/usr/bin/env bash
# Regression: process_one must not abort under set -e when captured stdout has no PR_URL line.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=vuln-scan-remote-lib.sh
source "$SCRIPT_DIR/vuln-scan-remote-lib.sh"

fail() {
  echo "FAIL: $1" >&2
  exit 1
}

# Mirrors run_remote_apply process_one classification (rc + captured stdout).
classify_remote_apply_capture() {
  local rc="$1"
  local out="$2"
  local pr_line
  pr_line="$(extract_pr_url_line_from_capture "$out")"
  if [[ "$rc" -eq 0 && "$pr_line" == PR_URL:http* ]]; then
    echo pr
  elif [[ "$rc" -eq 4 ]]; then
    echo block
  elif [[ "$rc" -eq 2 ]]; then
    echo fail
  else
    echo skip
  fi
}

[[ -z "$(extract_pr_url_line_from_capture "")" ]] \
  || fail "empty capture should yield empty PR_URL line"

# set -e: no match must not exit (this script would have died on the next lines).
[[ -z "$(extract_pr_url_line_from_capture $'branch set up to track origin/foo\nEverything up-to-date')" ]] \
  || fail "push noise without PR_URL should yield empty line"

mixed=$'To https://github.com/workers-world/foo.git\n * [new branch]      chore/fix-vulnerable-deps-2099 -> chore/fix-vulnerable-deps-2099\nPR_URL:https://github.com/workers-world/foo/pull/99'
line="$(extract_pr_url_line_from_capture "$mixed")"
[[ "$line" == "PR_URL:https://github.com/workers-world/foo/pull/99" ]] \
  || fail "expected PR_URL line from mixed stdout, got: $line"

[[ "$(classify_remote_apply_capture 1 '')" == skip ]] \
  || fail "rc=1 skip path should classify as skip without PR_URL"
[[ "$(classify_remote_apply_capture 1 'stderr-only noise')" == skip ]] \
  || fail "rc=1 with non-PR stdout should stay skip"

[[ "$(classify_remote_apply_capture 2 '')" == fail ]] \
  || fail "rc=2 fail path should classify as fail without PR_URL"
[[ "$(classify_remote_apply_capture 4 '')" == block ]] \
  || fail "rc=4 block path should classify as block without PR_URL"

[[ "$(classify_remote_apply_capture 0 "$mixed")" == pr ]] \
  || fail "rc=0 with PR_URL line should classify as pr"

echo "test-vuln-scan-remote-lib: ok"