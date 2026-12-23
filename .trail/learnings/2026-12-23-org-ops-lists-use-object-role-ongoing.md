---
title: Org ops lists use object.role filenames not mixed allowlist names
author: Ongoing-z
date: 2026-12-23
branch: dev_00_01_00
id: l-5eb3145f
scope: repo
status: active
src: agent
touches:
  - ".github/workflows/bump-cloudflare-deps.yml"
  - ".github/workflows/clean-stale-pr-branches.yml"
  - ".github/workflows/secret-scan.yml"
  - README.md
  - bump-cloudflare-dependencies/.bump-cloudflare-npm-deps-lib.mjs
  - bump-cloudflare-dependencies/bump-cloudflare-npm-deps.sh
  - bump-cloudflare-dependencies/test-bump-cloudflare-npm-deps-lib.sh
  - fleet/auto-merge.catalog.json
  - fleet/catalog.mjs
---

## Decided
- worker-support-action list files use `<object>.<role>`: `.allowlist` = include/keep, `.exclude` = skip, `.catalog.json` = structured config.
- Edit map: bump packages → `bump-cloudflare-dependencies/packages.allowlist`; skip repos → root `repos.exclude` (shared by bump/vuln/secret-scan/pr-branch-cleanup); keep branches → `pr-branch-cleanup/branches.allowlist`; bot auto-merge → `fleet/auto-merge.catalog.json`.
- Cloudflare weekly bump registers `@cloudflare/vitest-pool-workers` itself plus sandbox/containers/kumo/agents and other in-use CF packages; hono/typescript/react/sdk pins stay off this list.

## Tried and ruled out
- Keeping `cloudflare-npm-deps.allowlist` / `exclude-secrets.txt` / hardcoded `EXCLUDE=(...)` copies: same six repo names lived in four places and the package file did not look like the registry.

## Watch out
- Do not re-hardcode repo skip lists in bump or vuln-scan scripts; source `release/lists-lib.sh` and `repos.exclude`.
- In the code: `bump-cloudflare-dependencies/packages.allowlist`, `repos.exclude`, `pr-branch-cleanup/branches.allowlist`, `fleet/auto-merge.catalog.json`, `release/lists-lib.sh`.
