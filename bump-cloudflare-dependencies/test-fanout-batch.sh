#!/usr/bin/env bash
# Exercise staggered fan-out batching without opening production PRs.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=fanout-batch-lib.sh
source "$SCRIPT_DIR/fanout-batch-lib.sh"

export DRY_RUN=1
export FANOUT_BATCHING=1
export FANOUT_BATCH_SIZE=2
export FANOUT_BATCH_MIN_WAIT_SECONDS=0
export FANOUT_WAIT_FOR_CHECKS=0

fanout_reset_state
log="$(mktemp)"
trap 'rm -f "$log"' EXIT

{
  fanout_note_pr_opened "repo-a" "https://github.com/workers-world/repo-a/pull/101"
  fanout_note_pr_opened "repo-b" "https://github.com/workers-world/repo-b/pull/102"
  fanout_note_pr_opened "repo-c" "https://github.com/workers-world/repo-c/pull/103"
  fanout_note_pr_opened "repo-d" "https://github.com/workers-world/repo-d/pull/104"
  fanout_note_pr_opened "repo-e" "https://github.com/workers-world/repo-e/pull/105"
  fanout_flush_remaining_batch
} 2>"$log"

grep -q 'FANOUT_BATCH batch=1 action=wait_before_next pr_count=2' "$log" || {
  echo "expected first full batch boundary" >&2
  cat "$log" >&2
  exit 1
}
grep -q 'FANOUT_BATCH batch=2 action=wait_before_next pr_count=2' "$log" || {
  echo "expected second full batch boundary" >&2
  cat "$log" >&2
  exit 1
}
grep -q 'FANOUT_BATCH batch=3 action=final_partial pr_count=1' "$log" || {
  echo "expected final partial batch" >&2
  cat "$log" >&2
  exit 1
}
grep -q 'FANOUT_WAIT end mode=fixed_interval' "$log" || {
  echo "expected wait log after first batch" >&2
  cat "$log" >&2
  exit 1
}

# URL parser
line="$(_pr_url_to_repo_num "https://github.com/workers-world/foo/pull/42")"
[[ "$line" == "workers-world/foo 42" ]] || {
  echo "parse failed: $line" >&2
  exit 1
}

echo "test-fanout-batch: ok"