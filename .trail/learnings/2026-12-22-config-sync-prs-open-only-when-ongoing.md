---
title: Config-sync PRs open only when canonical templates are ahead of worker repos
author: Ongoing-z
date: 2026-12-22
branch: dev_00_01_00
id: l-eaabfb4f
scope: repo
status: active
src: agent
touches:
  - ".github/workflows/config-drift.yml"
  - README.md
  - config-drift-check/check-config-drift-remote.sh
  - config-drift-check/test-check-config-drift-remote.sh
  - fleet/auto-merge-catalog.json
  - fleet/test-fleet-catalog.sh
  - scripts/run-validate-checks.sh
---

## Decided
- Weekly config-drift now opens `config-sync` PRs for biome/npmrc/.github, but only files where the template is ahead. Worker-ahead files are skipped so a stale bundle cannot roll pins or biome backward.
- `fleet` catalog `config-sync.autoMerge` stays false until a few human-reviewed rounds look safe.
- Missing `worker-actions` bundle checkout is INCOMPLETE, not ".github drift". CI must checkout worker-actions next to templates.

## Tried and ruled out
- Blind `--sync-one` overwrite: rematch/manifest lag already rolled consumer pins backward.
- Treating `--check-one` non-zero as drift while swallowing stderr: sparse checkout without worker-actions made the whole fleet look drifted.

## Watch out
- Git timestamps on macOS need realpath (`/var` vs `/private/var`) or gate 2 reports UNKNOWN and skips writes.
- `$var` immediately before fullwidth punctuation breaks bash 3.2 `set -u`; use `${var}`.

In the code: `config-drift-check/sync-worker-configs-remote.sh`, `config-sync-lib.sh`, `.github/workflows/config-drift.yml`, `fleet/auto-merge-catalog.json`.
