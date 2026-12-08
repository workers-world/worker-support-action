#!/usr/bin/env bash
# Minimal assertions for bump-worker-compat-date.sh remote --check coverage (no network).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$SCRIPT_DIR/bump-worker-compat-date.sh"
WORKFLOW="$(cd "$SCRIPT_DIR/.." && pwd)/.github/workflows/config-drift.yml"

assert_contains() {
  local needle="$1" msg="$2" file="${3:-$SCRIPT}"
  if ! grep -qF -- "$needle" "$file"; then
    echo "FAIL: $msg (missing: $needle)" >&2
    exit 1
  fi
}

assert_eq() {
  local got="$1" want="$2" msg="$3"
  if [[ "$got" != "$want" ]]; then
    echo "FAIL: $msg (got=$got want=$want)" >&2
    exit 1
  fi
}

bash -n "$SCRIPT"

assert_contains "clone_skip_count" "must count clone SKIP on remote check"
assert_contains "INCOMPLETE: empty org listing" "must fail empty org listing"
assert_contains "INCOMPLETE: gh repo list failed" "must fail when gh repo list fails"
assert_contains "INCOMPLETE: clone_skip=" "must emit INCOMPLETE on clone SKIP"
assert_contains "clone-skipped (listed" "must report clone-skipped in remote check summary"
assert_contains "return 2" "incomplete coverage must exit 2 (not stale-only 1)"
# Pin the real decision branch in run_check_remote (not a reimplemented fixture).
assert_contains 'if [[ "$clone_skip_count" -gt 0 ]]; then' "must gate incomplete on clone_skip_count > 0"
assert_contains "INCOMPLETE:" "workflow must gate on INCOMPLETE as well as clone SKIP" "$WORKFLOW"

# Same sed regexes as .github/workflows/config-drift.yml compat summary fallback
# (listed/checked only — skip count is whole-log grep, not this summary parse).
sample='remote check: 12 repos, 3 stale, 2 clone-skipped (listed 74, threshold=2025-11-08)'
assert_eq "$(sed -n 's/^remote check: \([0-9]*\) repos,.*/\1/p' <<<"$sample")" "12" "workflow remote checked parser"
assert_eq "$(sed -n 's/.*listed \([0-9]*\),.*/\1/p' <<<"$sample")" "74" "workflow remote listed parser"
assert_contains "grep -cE 'SKIP .+clone failed'" "workflow counts SKIPs across both legs via log grep" "$WORKFLOW"

echo "test-bump-worker-compat-date-check-remote: ok"
