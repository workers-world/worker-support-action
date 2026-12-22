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
assert_contains "config_sync_probe_github_bundle" "must probe github bundle before scanning"
assert_contains "missing bundle templates" "must treat missing bundle as INCOMPLETE, not drift"
assert_contains "GITHUB_CHECK_INCOMPLETE" "must track github bundle incomplete during scan"
if grep -q 'sync-worker-github-configs.py" --check-one .*2>/dev/null' "$SCRIPT"; then
  echo "FAIL: --check-one must not swallow stderr (missing bundle would look like drift)" >&2
  exit 1
fi
assert_contains "templates-src/worker-actions" "workflow must checkout worker-actions next to templates" "$WORKFLOW"
assert_contains "sync-worker-configs-remote.sh" "workflow must apply config-sync PRs" "$WORKFLOW"
assert_contains 'CONFIG_DRIFT_CREATE_ISSUE: "0"' "weekly apply path must not open drift issue before PRs" "$WORKFLOW"
assert_contains "CLONE_SKIP_COUNT" "must count clone SKIP"
assert_contains "INCOMPLETE:" "must emit INCOMPLETE summary on partial coverage"
assert_contains "exit 1" "must non-zero exit on incomplete coverage"
assert_contains 'gh repo list workers-world failed' "must fail hard when gh repo list fails"
assert_contains 'listed=0' "must refuse empty org listing"
# Pin the summary-line contract consumed by config-drift.yml notify parsers.
assert_contains 'checked $REPO_COUNT repos, $DRIFT_COUNT drifted, $CLONE_SKIP_COUNT clone-skipped (listed $LISTED_COUNT' \
  "summary line must match workflow parsers"
# Defense-in-depth gate in workflow (script owns exit contract; workflow still
# refuses SKIP/INCOMPLETE on the success path).
assert_contains 'SKIP .+clone failed|INCOMPLETE:' "workflow must gate/fail on SKIP/INCOMPLETE" "$WORKFLOW"
assert_contains 'Fail job if coverage incomplete' "workflow must keep coverage fail-closed step" "$WORKFLOW"
# Compat-leg log gates from PR #72 (align with PR #59 style).
assert_contains 'SKIP .+clone failed' "workflow must gate/fail on any clone SKIP" "$WORKFLOW"
assert_contains 'remote check: [0-9]+ repos,' "workflow must require compat completion line" "$WORKFLOW"
assert_contains 'remote check reported 0 repos' "workflow must reject compat remote check: 0 repos" "$WORKFLOW"

# Same sed as workflow compat_repos parser.
compat_sample='remote check: 45 repos, 12 stale, 0 clone-skipped (listed 74, threshold=2026-11-07)'
assert_eq "$(sed -n 's/^remote check: \([0-9]*\) repos,.*/\1/p' <<<"$compat_sample")" "45" "workflow compat repos parser"
compat_zero='remote check: 0 repos, 0 stale, 0 clone-skipped (listed 0, threshold=2026-11-07)'
assert_eq "$(sed -n 's/^remote check: \([0-9]*\) repos,.*/\1/p' <<<"$compat_zero")" "0" "workflow compat zero-repos parser"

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

# Notify-failure parsers currently used by config-drift.yml:
# skip = grep -cE across both legs; checked/drifted/listed from drift summary.
assert_contains "grep -cE 'SKIP .+clone failed'" \
  "workflow must count SKIP lines across both legs" "$WORKFLOW"
sample='checked 16 repos, 1 drifted, 58 clone-skipped (listed 74, as-of 2026-12-07T13:49:00Z)'
assert_eq "$(sed -n 's/^checked \([0-9]*\) repos,.*/\1/p' <<<"$sample")" "16" "workflow checked parser"
assert_eq "$(sed -n 's/^checked [0-9]* repos, \([0-9]*\) drifted.*/\1/p' <<<"$sample")" "1" "workflow drifted parser"
assert_eq "$(sed -n 's/.*listed \([0-9]*\),.*/\1/p' <<<"$sample")" "74" "workflow listed parser"
# Drift summary still emits clone-skipped; pin format even though notify no longer
# parses that field (skip comes from grep -cE of SKIP lines).
assert_eq "$(sed -n 's/.* \([0-9]*\) clone-skipped.*/\1/p' <<<"$sample")" "58" "drift summary clone-skipped field"

echo "test-check-config-drift-remote: ok"
