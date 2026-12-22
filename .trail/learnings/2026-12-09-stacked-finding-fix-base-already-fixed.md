# finding_fix stacked on a source PR head that already carries the fix

## Decided
Issue 83 (compat INCOMPLETE on stderr) was filed against PR #62 @ sha `7c857e7`, but the source PR head had since advanced via merge batch #72 and already contained the core fix (INCOMPLETE counts line + clone-skip details moved to stdout in `bump-compat-date/bump-worker-compat-date.sh`, matching drift's convention). For the stacked PR we did not duplicate the fix; we pinned the contract with regression guards in `test-bump-worker-compat-date-check-exit.sh` (no `>&2` on `INCOMPLETE:` / clone-skip detail lines) and documented in the PR body that the core fix landed via batch merge.

## Tried and ruled out
Opening an empty stacked PR (GitHub refuses identical head/base content) — a no-diff PR is not creatable; hardening the test gives the stack a real, non-conflicting diff on the same file the finding touched.

## Watch out
Check whether the fix already exists on the stacking base (source PR head moves via `sch1: merge batch #N` commits) before re-implementing it — read the file at the base tip, not the finding sha. Also: sandbox has no `gh`/`curl`/`jq`; create PRs with node `https.request` + `GITHUB_TOKEN`.
