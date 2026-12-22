# Bump package.json must refresh package-lock version

## Decided
When package.json version is bumped for the release gate, package-lock.json root and packages[""].version must be refreshed in the same change (or a follow-up). This repo is dependency-free but still ships a lockfile so box-test `npm ci` succeeds; a stale lock version (0.1.3 while package.json is 0.1.7) breaks that path. Fix with `npm install --package-lock-only`, then verify with `npm ci`.

## Tried and ruled out
Manual hand-edit of only one version field — prefer `npm install --package-lock-only` so both top-level and packages[""] stay consistent.

## Watch out
Release bump commits that only touch package.json (e.g. chore bump to 0.1.7 on PR #76) leave the lockfile behind; finding_fix verify-and-refresh should sync the lock and prove `npm ci` exits 0.
