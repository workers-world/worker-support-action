#!/usr/bin/env bash
# Minimal assertions for check-config-drift-remote.sh (no network).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$SCRIPT_DIR/check-config-drift-remote.sh"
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

assert_contains "gh auth setup-git" "must configure git auth when GH_TOKEN is set"
assert_contains "CLONE_SKIP_COUNT" "must count clone SKIP"
assert_contains "INCOMPLETE:" "must emit INCOMPLETE summary on partial coverage"
assert_contains "exit 1" "must non-zero exit on incomplete coverage"
# Pin the summary-line contract consumed by config-drift.yml notify parsers.
assert_contains 'clone-skipped (listed' "summary line must include clone-skipped (listed …)"
assert_contains 'SKIP .+clone failed' "workflow must gate/fail on any clone SKIP" "$WORKFLOW"

# Fixture: coverage incomplete decision (mirrors script condition).
coverage_incomplete() {
  local clone_skip_count="$1" listed_count="$2" repo_count="$3"
  if [[ $clone_skip_count -gt 0 ]] || { [[ $listed_count -gt 0 ]] && [[ $repo_count -lt $listed_count ]]; }; then
    echo 1
  else
    echo 0
  fi
}

assert_eq "$(coverage_incomplete 1 74 16)" "1" "any clone SKIP => incomplete"
assert_eq "$(coverage_incomplete 0 74 74)" "0" "full clone coverage => complete"
assert_eq "$(coverage_incomplete 0 10 0)" "1" "listed>0 but checked=0 => incomplete"
assert_eq "$(coverage_incomplete 0 0 0)" "0" "empty org list is not incomplete"

# Same sed regexes as .github/workflows/config-drift.yml notify parsing.
sample='checked 16 repos, 1 drifted, 58 clone-skipped (listed 74, as-of 2026-12-07T13:49:00Z)'
assert_eq "$(sed -n 's/^checked \([0-9]*\) repos,.*/\1/p' <<<"$sample")" "16" "workflow checked parser"
assert_eq "$(sed -n 's/^checked [0-9]* repos, \([0-9]*\) drifted.*/\1/p' <<<"$sample")" "1" "workflow drifted parser"
assert_eq "$(sed -n 's/.* \([0-9]*\) clone-skipped.*/\1/p' <<<"$sample")" "58" "workflow clone-skipped parser"
assert_eq "$(sed -n 's/.*listed \([0-9]*\),.*/\1/p' <<<"$sample")" "74" "workflow listed parser"

echo "test-check-config-drift-remote: ok"
