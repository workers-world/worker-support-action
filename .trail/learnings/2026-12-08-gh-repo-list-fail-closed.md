# Failed/empty gh repo list must not reach success

## Decided
Both config-drift remote legs capture `gh repo list` exit status before the scan loop. Failure or listed=0 emits `INCOMPLETE:` on stdout and exits non-zero (drift exit 1; compat incomplete return 2 so workflow does not mask it as stale-only 1). Workflow gates also match `INCOMPLETE:` because empty listing produces no `SKIP …: clone failed` lines.

## Tried and ruled out
Relying on `for name in $(gh repo list …)` under `set -e`: substitution failure often yields an empty loop with exit 0, so listed=0 was treated as complete coverage. Relying only on drift-leg listed>0 gates still lets a later failed compat listing print `remote check: 0 repos` and reach 「完成」.

## Watch out
Sibling stacked PRs may touch the same compat `run_check_remote` / workflow gates; keep incomplete → exit 2 distinct from stale-only.
