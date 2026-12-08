# compat-leg incomplete must exit 2 not stale-1

## Decided
config-drift compat remote --check treats incomplete coverage (clone SKIP, empty/failed org listing) as exit 2 + INCOMPLETE on stdout; stale-only stays exit 1 so the workflow can keep stale non-fatal while still failing incomplete scans before 「完成」.

## Tried and ruled out
Relying only on workflow SKIP grep: empty listing has no SKIP line and exit 1 is masked as stale-ok after source REV1.

## Watch out
Sibling fix PR about stale exit-0 may touch the same run_check_remote; keep incomplete → exit 2 distinct from stale.
