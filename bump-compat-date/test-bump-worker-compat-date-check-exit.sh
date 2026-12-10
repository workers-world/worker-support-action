#!/usr/bin/env bash
# Assert --check contracts: polarity of check_worker_dir + exit 0 on findings;
# remote check fails on clone SKIP / listed=0 / checked=0 / INCOMPLETE;
# workflow keeps log gates so residual SKIP cannot success→「完成」.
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

assert_contains "same contract as check-config-drift-remote.sh" \
  "must document exit-0-on-findings symmetry with drift"
# Exact call sites: bare `if check_worker_dir` would list fresh repos as 过期清单
# (finding f01f7d7f163a30ed / issue 75). Exit 1 = stale → must invert.
assert_contains 'if ! check_worker_dir "$dir" "$w"; then' \
  "run_check_local must count stale via inverted check_worker_dir exit"
assert_contains 'if ! check_worker_dir "$workdir/$name" "$name"; then' \
  "run_check_remote must count stale via inverted check_worker_dir exit"
assert_contains "INCOMPLETE: clone_skip=" \
  "remote check must emit INCOMPLETE on clone coverage failure"
# INCOMPLETE / counts / clone-skip details must be stdout: the workflow compat step
# pipes only stdout through `tee -a config-drift.log`, so stderr never reaches the
# failure mail body (sibling drift script convention: INCOMPLETE 走 stdout 便于 tee).
if grep -nE 'INCOMPLETE:.*>&2|clone skip details:.*>&2|clone_skip_report.*>&2' "$SCRIPT"; then
  echo "FAIL: INCOMPLETE / clone-skip details must be stdout (tee config-drift.log), not >&2" >&2
  exit 1
fi
assert_contains "clone_skip_count" \
  "remote check must count clone SKIP"
assert_contains "coverage_incomplete" \
  "remote check must gate exit on incomplete coverage"
assert_contains 'gh repo list workers-world failed' \
  "must fail hard when gh repo list fails"
assert_contains 'listed=0' \
  "must refuse empty org listing"
assert_contains 'repo_count -eq 0' \
  "must refuse remote check: 0 repos (zero participating coverage)"

# Workflow must keep a log gate so clone SKIP cannot success→「完成」.
assert_contains 'SKIP .+clone failed' "workflow must gate/fail on any clone SKIP" "$WORKFLOW"
assert_contains 'remote check: [0-9]+ repos,' "workflow must require compat completion line" "$WORKFLOW"
assert_contains 'remote check reported 0 repos' "workflow must reject compat remote check: 0 repos" "$WORKFLOW"
assert_contains 'Fail job if coverage incomplete' "workflow must keep defense-in-depth coverage gate" "$WORKFLOW"

# Same sed as workflow compat_repos parser (summary may include clone-skipped).
compat_sample='remote check: 45 repos, 12 stale, 0 clone-skipped (listed 74, threshold=2026-11-07)'
assert_eq "$(sed -n 's/^remote check: \([0-9]*\) repos,.*/\1/p' <<<"$compat_sample")" "45" "workflow compat repos parser"
compat_zero='remote check: 0 repos, 0 stale, 0 clone-skipped (listed 0, threshold=2026-11-07)'
assert_eq "$(sed -n 's/^remote check: \([0-9]*\) repos,.*/\1/p' <<<"$compat_zero")" "0" "workflow compat zero-repos parser"

# Callers must invert check_worker_dir (exit 1 = stale; exit 0 = fresh/no-config).
# A bare `if check_worker_dir` would count fresh repos into --create-issue 过期清单.
assert_contains 'if ! check_worker_dir "$dir" "$w"; then' \
  "run_check_local must count stale via inverted check_worker_dir exit"
assert_contains 'if ! check_worker_dir "$workdir/$name" "$name"; then' \
  "run_check_remote must count stale via inverted check_worker_dir exit"

# Polarity of check_worker_dir return vs accumulation (stand-in of real contract).
check_worker_dir_mimic() {
  local current="$1" threshold="$2"
  local stale=0
  if [[ -z "$current" ]]; then
    return 1
  fi
  if [[ "$current" < "$threshold" ]]; then
    stale=1
  fi
  return "$stale"
}

accumulate() {
  local current="$1" threshold="$2"
  # Mirrors fixed call sites: if ! check_worker_dir
  if ! check_worker_dir_mimic "$current" "$threshold"; then
    echo counted
  else
    echo skipped
  fi
}

assert_eq "$(accumulate "2024-01-01" "2025-11-01")" "counted" "stale date must accumulate"
assert_eq "$(accumulate "2025-12-01" "2025-11-01")" "skipped" "fresh date must not accumulate"
assert_eq "$(accumulate "" "2025-11-01")" "counted" "missing date must accumulate"

# Multi-repo counting: exit 1=stale / 0=fresh — inverted callers only.
count_stale_like_callers() {
  local -a exits=("$@")
  local stale_count=0 e
  for e in "${exits[@]}"; do
    if ! return_stale_status "$e"; then
      stale_count=$((stale_count + 1))
    fi
  done
  echo "$stale_count"
}
return_stale_status() {
  return "$1"
}
assert_eq "$(count_stale_like_callers 0 1 0 1)" "2" "mixed exits: only stale (1) accumulate"
assert_eq "$(count_stale_like_callers 0 0 0)" "0" "all-fresh must yield stale_count=0"
assert_eq "$(count_stale_like_callers 1 1 1)" "3" "all-stale must yield stale_count=3 (issue should open)"

# Coverage incomplete decision (mirrors run_check_remote post-list gate).
# listed=0 is refused before the loop; repo_count is *participating* count
# (not clone count) — unlike drift, repo < listed is expected after meta filter.
coverage_incomplete() {
  local clone_skip_count="$1" listed_count="$2" repo_count="$3"
  if [[ $listed_count -eq 0 ]] || [[ $clone_skip_count -gt 0 ]] || [[ $repo_count -eq 0 ]]; then
    echo 1
  else
    echo 0
  fi
}
assert_eq "$(coverage_incomplete 1 74 16)" "1" "any clone SKIP => incomplete"
assert_eq "$(coverage_incomplete 0 74 40)" "0" "participants>0 and no clone SKIP => complete"
assert_eq "$(coverage_incomplete 0 74 0)" "1" "listed>0 but checked=0 => incomplete"
assert_eq "$(coverage_incomplete 0 0 0)" "1" "listed=0 => incomplete (refuse false 完成)"
# Non-participants after meta filter must NOT be treated as incomplete.
assert_eq "$(coverage_incomplete 0 74 12)" "0" "repo < listed is OK when participants>0"

# Call sites must not use the inverted-wrong polarity.
if grep -nE 'if check_worker_dir ' "$SCRIPT" | grep -v 'if ! check_worker_dir'; then
  echo "FAIL: found non-inverted if check_worker_dir call site" >&2
  grep -nE 'if check_worker_dir ' "$SCRIPT" >&2 || true
  exit 1
fi

# Must not gate check exit on stale_count==0 anymore.
if grep -nE '\[\[ "\$stale_count" -eq 0 \]\]' "$SCRIPT"; then
  echo "FAIL: stale_count==0 exit gate still present" >&2
  exit 1
fi

# Polarity: check_worker_dir-style exit (1=stale) must increment only on failure.
count_stale_like_callers() {
  local -a exits=("$@")
  local stale_count=0 e
  for e in "${exits[@]}"; do
    if ! return_stale_status "$e"; then
      stale_count=$((stale_count + 1))
    fi
  done
  echo "$stale_count"
}
return_stale_status() {
  return "$1"
}

got="$(count_stale_like_callers 0 1 0 1)"
if [[ "$got" != "2" ]]; then
  echo "FAIL: inverted counting expected 2 stale from exits 0 1 0 1, got $got" >&2
  exit 1
fi
got="$(count_stale_like_callers 0 0 0)"
if [[ "$got" != "0" ]]; then
  echo "FAIL: all-fresh must yield stale_count=0, got $got" >&2
  exit 1
fi
got="$(count_stale_like_callers 1 1 1)"
if [[ "$got" != "3" ]]; then
  echo "FAIL: all-stale must yield stale_count=3 (issue should open), got $got" >&2
  exit 1
fi

echo "test-bump-worker-compat-date-check-exit: ok"
