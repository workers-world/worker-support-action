# compat check-exit test: keep one polarity assertion copy

## Decided
`test-bump-worker-compat-date-check-exit.sh` must keep a single `assert_contains` pair for the local/remote `if ! check_worker_dir` call sites and a single `count_stale_like_callers` / `return_stale_status` block (assert_eq for 2/0/3). Duplicate copies from a merge are harmless until one diverges on a later edit.

## Tried and ruled out
Leaving both copies as "belt and suspenders" — same bodies, so no extra coverage; maintenance risk outweighs redundancy.

## Watch out
When merging stacked polarity/coverage fixes into this script, grep for a second `count_stale_like_callers` or a second `if ! check_worker_dir "$dir"` assert before landing.
