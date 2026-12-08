#!/usr/bin/env bash
# Assert --check exit contract: stale findings must not fail (align with drift).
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

assert_not_contains_near() {
  # After the local/remote check summary, must not gate exit on stale_count==0.
  local section="$1" msg="$2"
  if awk -v sec="$section" '
    $0 ~ sec { insec=1 }
    insec && /\[\[ "\$stale_count" -eq 0 \]\]/ { found=1 }
    insec && /^}/ { exit }
    END { exit found ? 0 : 1 }
  ' "$SCRIPT"; then
    echo "FAIL: $msg (still exits non-zero when stale_count>0)" >&2
    exit 1
  fi
}

bash -n "$SCRIPT"

assert_contains "same contract as check-config-drift-remote.sh" \
  "must document exit-0-on-findings symmetry with drift"

assert_not_contains_near "run_check_local()" \
  "run_check_local must not fail the job on stale findings"
assert_not_contains_near "run_check_remote()" \
  "run_check_remote must not fail the job on stale findings"

# Behavioral: source a tiny stand-in of the old vs new gate.
stale_gate_old() {
  local stale_count="$1"
  [[ "$stale_count" -eq 0 ]]
}
stale_gate_new() {
  local stale_count="$1"
  # New contract: findings reported; always succeed after a completed scan.
  return 0
}

if stale_gate_old 0; then :; else
  echo "FAIL: old gate should succeed when stale_count=0" >&2
  exit 1
fi
if stale_gate_old 3; then
  echo "FAIL: old gate should fail when stale_count>0 (sanity)" >&2
  exit 1
fi
if ! stale_gate_new 3; then
  echo "FAIL: new gate must succeed when stale_count>0" >&2
  exit 1
fi
if ! stale_gate_new 0; then
  echo "FAIL: new gate must succeed when stale_count=0" >&2
  exit 1
fi

echo "test-bump-worker-compat-date-check-exit: ok"
