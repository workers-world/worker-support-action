---
title: Fleet catalog now auto-merges worker-actions bundle backfill PRs
author: Ongoing-z
date: 2026-12-22
branch: dev_00_01_00
id: l-66d8795a
scope: repo
status: active
src: agent
touches:
  - README.md
  - fleet/auto-merge-catalog.json
  - fleet/test-fleet-catalog.sh
---

## Decided
- Catalog types `bundle-backfill` and `dev-pin-align` default `autoMerge=true`. Match title prefix plus head prefix so human PRs with similar titles do not merge.
- `fleet-merge-ready` daily cron is the leak repair for these PRs, same as other catalog types.

## Watch out
- Title-only match is not enough; head must be `chore/actions-bundle-` or `chore/dev-align-nested-pins`.
- In the code: `fleet/auto-merge-catalog.json`, `fleet/test-fleet-catalog.sh`.
