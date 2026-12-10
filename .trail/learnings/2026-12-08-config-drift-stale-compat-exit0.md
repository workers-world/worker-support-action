# config-drift: stale compat_date findings exit 0 like drift

## Decided
In the config-drift weekly job, stale compat_date is a finding (open issue + job success / 「完成」), not a failure. `bump-worker-compat-date.sh --check` must exit 0 after reporting stale; clone SKIP / INCOMPLETE still fails the job. This matches `check-config-drift-remote.sh` (drift found → exit 0; incomplete → exit 1).

`check_worker_dir` returns 1 on stale — callers must use `if ! check_worker_dir` when accumulating findings. The pre-fix `if check_worker_dir` polarity listed fresh repos in issues (see issue 57 dates like 2026-12-01).

## Tried and ruled out
Leaving `--check` exit non-zero on stale and relying on workflow `|| true` / dropping pipefail — that would re-mask real failures that PR #59 introduced pipefail to preserve.

## Watch out
Do not treat weekly stale_count>0 as 「失败」 mail. pipefail stays; the script contract is what aligns with drift. Keep `if ! check_worker_dir` polarity.
