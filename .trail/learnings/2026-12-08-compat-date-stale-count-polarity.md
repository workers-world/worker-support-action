# compat_date check: stale_count must invert check_worker_dir exit

## Decided
`check_worker_dir` returns exit 1 when stale and 0 when fresh/no-config. Callers that feed `--create-issue` must use `if ! check_worker_dir …` before incrementing `stale_count` / `stale_lines`. Exit-0-on-findings (weekly job 「完成」) stays; only the counting polarity was wrong.

## Tried and ruled out
Changing `check_worker_dir` to return 0 on stale (like npm-deps `check_repo_dir`) would also work, but would retcon early `return 0` for missing wrangler into a false stale signal unless those paths were rewritten too. Fixing the two callers is the smaller change.

## Watch out
A bare `if check_worker_dir` lists fresh repos in 过期清单 and yields `stale_count=0` for all-stale orgs (no issue). Keep the polarity assertion in `test-bump-worker-compat-date-check-exit.sh`.
