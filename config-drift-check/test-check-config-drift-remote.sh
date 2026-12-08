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
assert_contains 'INCOMPLETE: gh repo list failed' "must fail hard when gh repo list fails (stdout INCOMPLETE for tee)"
assert_contains 'INCOMPLETE: gh repo list returned 0 repos' "must refuse empty org listing"
# Pin the summary-line contract consumed by config-drift.yml notify parsers.
assert_contains 'checked $REPO_COUNT repos, $DRIFT_COUNT drifted, $CLONE_SKIP_COUNT clone-skipped (listed $LISTED_COUNT' \
  "summary line must match workflow parsers"
assert_contains 'SKIP .+clone failed|INCOMPLETE:' "workflow must gate on clone SKIP or INCOMPLETE" "$WORKFLOW"
# Non-zero only: gh list failure prints "remote check: 0 repos," which must not pass.
assert_contains 'remote check: [1-9][0-9]* repos,' "workflow must require non-zero compat completion line" "$WORKFLOW"
assert_contains 'compat remote check repos=0' "gate must refuse compat 0-repos completion" "$WORKFLOW"
assert_contains 'remote check reported 0 repos' "workflow must reject compat remote check: 0 repos" "$WORKFLOW"

# Fixture: coverage incomplete decision (mirrors script condition).
coverage_incomplete() {
  local clone_skip_count="$1" listed_count="$2" repo_count="$3"
  if [[ $listed_count -eq 0 ]] || [[ $clone_skip_count -gt 0 ]] || [[ $repo_count -lt $listed_count ]]; then
    echo 1
  else
    echo 0
  fi
}

assert_eq "$(coverage_incomplete 1 74 16)" "1" "any clone SKIP => incomplete"
assert_eq "$(coverage_incomplete 0 74 74)" "0" "full clone coverage => complete"
assert_eq "$(coverage_incomplete 0 10 0)" "1" "listed>0 but checked=0 => incomplete"
assert_eq "$(coverage_incomplete 0 0 0)" "1" "listed=0 => incomplete (refuse false 完成)"

# Same sed regexes as .github/workflows/config-drift.yml notify parsing.
sample='checked 16 repos, 1 drifted, 58 clone-skipped (listed 74, as-of 2026-12-07T13:49:00Z)'
assert_eq "$(sed -n 's/^checked \([0-9]*\) repos,.*/\1/p' <<<"$sample")" "16" "workflow checked parser"
assert_eq "$(sed -n 's/^checked [0-9]* repos, \([0-9]*\) drifted.*/\1/p' <<<"$sample")" "1" "workflow drifted parser"
assert_eq "$(sed -n 's/.* \([0-9]*\) clone-skipped.*/\1/p' <<<"$sample")" "58" "workflow clone-skipped parser"
assert_eq "$(sed -n 's/.*listed \([0-9]*\),.*/\1/p' <<<"$sample")" "74" "workflow listed parser"

# Compat completion: 0 repos must fail the non-zero regex; >0 must pass.
compat_zero='remote check: 0 repos, 0 stale (threshold=2025-01-01)'
compat_ok='remote check: 12 repos, 1 stale (threshold=2025-01-01)'
if echo "$compat_zero" | grep -qE '^remote check: [1-9][0-9]* repos,'; then
  echo "FAIL: zero-repos completion must not match non-zero regex" >&2
  exit 1
fi
if ! echo "$compat_ok" | grep -qE '^remote check: [1-9][0-9]* repos,'; then
  echo "FAIL: non-zero completion must match non-zero regex" >&2
  exit 1
fi
assert_eq "$(sed -n 's/^remote check: \([0-9]*\) repos,.*/\1/p' <<<"$compat_zero")" "0" "compat repos parser (0)"
assert_eq "$(sed -n 's/^remote check: \([0-9]*\) repos,.*/\1/p' <<<"$compat_ok")" "12" "compat repos parser (12)"

echo "test-check-config-drift-remote: ok"
