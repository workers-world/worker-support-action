#!/usr/bin/env bash
# Assert --check contracts: polarity of check_worker_dir + exit 0 on findings;
# remote check fails on clone SKIP / listed=0 / checked=0 / INCOMPLETE.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$SCRIPT_DIR/bump-worker-compat-date.sh"

assert_contains() {
  local needle="$1" msg="$2"
  if ! grep -qF -- "$needle" "$SCRIPT"; then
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
assert_contains "if ! check_worker_dir" \
  "call sites must invert check_worker_dir (exit 1 = stale)"
assert_contains "INCOMPLETE:" \
  "remote check must emit INCOMPLETE on clone coverage failure"
assert_contains "clone_skip_count" \
  "remote check must count clone SKIP"
assert_contains 'gh repo list workers-world failed' \
  "must fail hard when gh repo list fails"
assert_contains 'listed=0' \
  "must refuse empty org listing"
assert_contains 'repo_count -eq 0' \
  "must refuse remote check: 0 repos (zero participating coverage)"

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

echo "test-bump-worker-compat-date-check-exit: ok"
