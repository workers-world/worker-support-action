# compat remote check: 0 repos / listed=0 must not 「完成」

## Decided
`bump-worker-compat-date.sh --check --remote` coverage gate is not clone_skip alone.
Refuse success when `gh repo list` fails, `listed=0`, or `repo_count=0` (zero
participating coverage after `compat_participates`, e.g. corrupt/empty repo-meta).
Emit `INCOMPLETE:` / `FAIL:` / `META-ERROR` on stdout so `tee config-drift.log` keeps them.
`repo_count < listed_count` is expected (meta filter) — unlike drift, do not treat that as incomplete.

## Tried and ruled out
Copying drift's `repo_count < listed_count` gate onto compat — false INCOMPLETE whenever
non-worker repos are listed. Compat `repo_count` is post-participates; drift's is post-clone.

## Watch out
`for x in $(gh …)` with `set -e` does not fail on empty/failed substitution; capture
`list_out="$(gh …)"` and check status / listed_count explicitly.
