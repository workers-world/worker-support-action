---
title: Fleet bot PR auto-merge is catalog-gated and must fail loudly
author: Ongoing-z
date: 2026-12-22
branch: dev_00_01_00
id: l-63b6c229
scope: repo
status: active
src: agent
touches:
  - ".github/workflows/bump-cloudflare-deps.yml"
  - ".github/workflows/bump-compat-date.yml"
  - ".github/workflows/vuln-scan.yml"
  - README.md
  - bump-cloudflare-dependencies/bump-cloudflare-npm-deps.sh
  - bump-compat-date/bump-worker-compat-date.sh
  - package.json
  - scripts/run-validate-checks.sh
  - vuln-scan/bump-vulnerable-npm-deps.sh
---

## Decided
- Bot PR auto-merge is controlled by `fleet/auto-merge-catalog.json` (`autoMerge` per type). Open PRs with `fleet:<id>` always; add `fleet:ready` and `gh pr merge --auto --squash` only when that type is true.
- `--auto` failures must `::error::` and step summary. WARN-only hid the real cause: most repos had Allow auto-merge off, so Inbox filled with Ready to merge.
- `fleet-merge-ready` squash-merges catalog matches after green or no required checks, and does not depend on each repo Allow auto-merge. Daily cron is leak repair, not a 30-minute org scan Worker.

## Tried and ruled out
- Relying only on GitHub native `--auto`: fails closed when the repo setting is off, and the old scripts swallowed that as WARN.
- Stamping `fleet:ready` at `gh pr create` before reading catalog: turning `autoMerge` off would still let layer-2 CI squash-merge.

## Watch out
- `fleet-merge-ready` matches catalog title+head even without labels, so unlabeled bump PRs can merge; sch1 / human feature PRs must not match those titles/heads.
- In the code: `fleet/enable-fleet-automerge.sh`, `fleet/merge-ready-prs.sh`, bump scripts in `bump-cloudflare-dependencies/`, `bump-compat-date/`, `vuln-scan/`.
