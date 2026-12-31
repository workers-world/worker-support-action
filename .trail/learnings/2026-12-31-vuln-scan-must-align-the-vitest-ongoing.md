---
title: vuln-scan must align the vitest family and harden lock/smoke gates
author: Ongoing-z
date: 2026-12-31
branch: dev_00_01_00
id: l-27240d4a
scope: repo
status: active
src: agent
touches:
  - ".github/workflows/bump-cloudflare-deps.yml"
  - ".github/workflows/vuln-scan.yml"
  - bump-cloudflare-dependencies/bump-cloudflare-npm-deps.sh
  - vuln-scan/.vuln-scan-lib.mjs
  - vuln-scan/bump-vulnerable-npm-deps.sh
  - vuln-scan/test-vuln-scan-lib.sh
  - package.json
---

## Decided
- When OSV pins `vitest` to an exact minFix, also pin any existing `@vitest/coverage-v8`, `@vitest/ui`, `@vitest/browser`, and `@vitest/mocker` to that same exact version. coverage-v8 peers an exact vitest version; leaving the family behind makes `npm install --package-lock-only` fail, and npm 10 then crashes with `Cannot read properties of null (reading 'edgesOut')`.
- After clone, if `@workers-world:registry=https://npm.pkg.github.com` is missing, inject the template `.npmrc` (registry + `NODE_AUTH_TOKEN`) before npm. Without it, `@workers-world/*` is fetched from `registry.npmjs.org` and 404s.
- Run scan jobs on npm 11. npm 10 arborist is the `edgesOut` crash even when the lock is already on a patched vitest.
- If the original lock's first nested indent is 4 spaces, rewrite the refreshed lock to 4 spaces. `npm install --package-lock-only` writes npm's default 2 spaces and skips postinstall formatters.
- Pre-PR smoke must test `package.json` `scripts` for the exact key `check` / `test` / `lint`. `grep -qw test` matches `test:share`.
- Apply the same smoke exact-key, lock-indent, npmrc, and npm 11 fixes to the WW-239 bump-cloudflare path.

## Tried and ruled out
- Pinning only `vitest` and hoping npm would lift coverage: peer stays on the old exact vitest and lock refresh BLOCKS.
- Matching smoke scripts with `grep -qw`: manim-playground-worker has `test:share` and no `test`, so `npm run test` fails Missing script.

## Watch out
- Scan `git add` only stages `package.json` and the lockfile; a clone-injected `.npmrc` is not committed. Repos that still lack `.npmrc` on origin need the template committed in-repo.
- `@cloudflare/vitest-pool-workers@0.8.x` peers vitest 2–3. A scan bump of vitest to 4.x will fail smoke until the consumer moves pool-workers to the vitest 4 line and `cloudflareTest` config.
- `agents@0.20.1` peers exact `@modelcontextprotocol/client@2.0.0`; OSV minFix 2.3.0 cannot `npm ci` until agents is lifted to a release that accepts client 2.3+.

In the code: `vuln-scan/.vuln-scan-lib.mjs` `alignVitestFamily`; `vuln-scan/bump-vulnerable-npm-deps.sh` `ensure_packages_npmrc` / `pkg_has_script` / `rewrite_lock_indent`; same helpers in `bump-cloudflare-dependencies/bump-cloudflare-npm-deps.sh`; npm 11 in `.github/workflows/vuln-scan.yml` and `bump-cloudflare-deps.yml`.
