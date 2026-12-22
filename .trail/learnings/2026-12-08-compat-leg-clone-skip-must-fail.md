# config-drift compat leg: clone SKIP must fail (not 「完成」)

## Decided
`bump-worker-compat-date.sh --check --remote` exits 0 on stale findings only. Clone SKIP / empty listing must set coverage incomplete, print `INCOMPLETE:` on stdout, and exit 1. `config-drift.yml` keeps a log gate (SKIP / missing `remote check:` / `0 repos`) plus a defense-in-depth `Fail job if coverage incomplete` step so residual SKIP cannot reach success→「完成」.

## Tried and ruled out
Relying on comments alone after making stale exit 0, or putting the only SKIP check inside `if: failure()` mail — that cannot block the success notify path.

## Watch out
`repo_count` in `run_check_remote` counts compat participants, not successful clones — do not treat `repo_count < listed_count` as incomplete; use `clone_skip_count` / `listed_count==0`.
