#!/usr/bin/env bash
# Minimal assertions for bump-worker-compat-date.sh remote --check coverage (no network).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$SCRIPT_DIR/bump-worker-compat-date.sh"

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
WORKFLOW="$(cd "$SCRIPT_DIR/.." && pwd)/.github/workflows/config-drift.yml"
assert_contains "INCOMPLETE:" "workflow must gate on INCOMPLETE as well as clone SKIP" "$WORKFLOW"

# Fixture: coverage incomplete decision for compat remote check.
coverage_incomplete() {
  local clone_skip_count="$1"
  if [[ "$clone_skip_count" -gt 0 ]]; then
    echo 1
  else
    echo 0
  fi
}

assert_eq "$(coverage_incomplete 1)" "1" "any clone SKIP => incomplete"
assert_eq "$(coverage_incomplete 0)" "0" "no clone SKIP => complete"

echo "test-bump-worker-compat-date-check-remote: ok"
