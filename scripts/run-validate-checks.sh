#!/usr/bin/env bash
# Same checks as validate.yml "Check scripts and workflows" (box-test / npm test).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

maybe_py_compile() {
  local target="$1"
  if command -v python3 >/dev/null 2>&1; then
    python3 -m py_compile "$target"
  else
    echo "SKIP python3 py_compile $target (python3 not on PATH)"
  fi
}

test -x bump-compat-date/bump-worker-compat-date.sh
test -x bump-cloudflare-dependencies/bump-cloudflare-npm-deps.sh
test -f release/resolve-release-branch.sh
bash -n release/resolve-release-branch.sh
bash -n release/lists-lib.sh
bash release/test-resolve-release-branch.sh
bash release/test-git-fetch-updates-origin-ref.sh
bash release/test-lists-lib.sh
test -f bump-cloudflare-dependencies/packages.allowlist
test -f repos.exclude
test -f release/lists-lib.sh
test -f bump-cloudflare-dependencies/.bump-cloudflare-npm-deps-lib.mjs
test -f config-drift-check/check-config-drift-remote.sh
test -f config-drift-check/config-sync-lib.sh
test -x config-drift-check/sync-worker-configs-remote.sh
test -x secret-scan/scan-secrets.sh
bash -n bump-compat-date/bump-worker-compat-date.sh
bash bump-compat-date/test-bump-worker-compat-date-check-exit.sh
bash -n bump-cloudflare-dependencies/bump-cloudflare-npm-deps.sh
bash bump-cloudflare-dependencies/test-bump-cloudflare-npm-deps-lib.sh
bash bump-cloudflare-dependencies/test-fanout-batch.sh
bash -n config-drift-check/check-config-drift-remote.sh
bash -n config-drift-check/config-sync-lib.sh
bash -n config-drift-check/sync-worker-configs-remote.sh
bash config-drift-check/test-check-config-drift-remote.sh
bash config-drift-check/test-config-sync-gates.sh
bash -n secret-scan/scan-secrets.sh
maybe_py_compile secret-scan/scan-secrets.py
maybe_py_compile pr-branch-cleanup/clean-stale-pr-branches.py
test -f pr-branch-cleanup/branches.allowlist
test -f .github/workflows/bump-compat-date.yml
test -f .github/workflows/bump-cloudflare-deps.yml
test -f .github/workflows/config-drift.yml
test -f .github/workflows/secret-scan.yml
test -f .github/workflows/clean-stale-pr-branches.yml
test -f .github/workflows/vuln-scan.yml
test -f .github/workflows/fleet-merge-ready.yml
test -f .github/workflows/enable-allow-auto-merge.yml
test -f .github/workflows/tag-release.yml
test -f fleet/auto-merge.catalog.json
test -f fleet/catalog.mjs
test -x fleet/enable-fleet-automerge.sh
test -x fleet/enable-allow-auto-merge.sh
test -x fleet/merge-ready-prs.sh
bash -n fleet/enable-fleet-automerge.sh
bash -n fleet/enable-allow-auto-merge.sh
bash -n fleet/merge-ready-prs.sh
bash fleet/test-fleet-catalog.sh
node -e "const v=require('./package.json').version; if(!/^[0-9]+\.[0-9]+\.[0-9]+$/.test(String(v))) { console.error('package.json version 须为 X.Y.Z，当前: '+v); process.exit(1); }"
node -e "const m=require('./.ww-repo.json'); if(m.type!=='action') { console.error('.ww-repo.json type 应为 action，当前: '+m.type); process.exit(1); }"
test -x vuln-scan/bump-vulnerable-npm-deps.sh
test -f vuln-scan/.vuln-scan-lib.mjs
test -f vuln-scan/fixtures/vuln-shape/osv-results.json
bash -n vuln-scan/bump-vulnerable-npm-deps.sh
bash vuln-scan/test-vuln-scan-lib.sh
bash vuln-scan/test-vuln-scan-remote-lib.sh
test -f secret-scan/gitleaks.toml

echo "run-validate-checks: ok"