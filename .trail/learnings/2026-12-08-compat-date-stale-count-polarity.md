# compat_date check: stale_count must invert check_worker_dir exit

## Decided
`check_worker_dir` returns exit 1 when stale (or missing compatibility_date) and 0 when fresh/no-config. Callers that feed `--create-issue` / `stale_lines` must use `if ! check_worker_dir …` before incrementing `stale_count`. PR #72's INCOMPLETE/`stale=$stale_count` path and `$stale_count -gt 0` issue gate consume this count — wrong polarity lists fresh repos and omits real stale ones (finding f01f7d7f163a30ed / issue 75). Exit-0-on-findings (weekly job 「完成」) stays; only the counting polarity must stay inverted.

## Tried and ruled out
Changing `check_worker_dir` to return 0 on stale (like npm-deps `check_repo_dir`) would also work, but would retcon early `return 0` for missing wrangler into a false stale signal unless those paths were rewritten too. Fixing the two callers is the smaller change.

## Watch out
A bare `if check_worker_dir` lists fresh repos in 过期清单 and yields `stale_count=0` for all-stale orgs (no issue). Keep the exact local/remote `if ! check_worker_dir` assertions in `test-bump-worker-compat-date-check-exit.sh`.
