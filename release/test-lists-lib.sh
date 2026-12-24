#!/usr/bin/env bash
# Name-list convention + lists-lib.sh
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lists-lib.sh
source "$ROOT/release/lists-lib.sh"

fail() { echo "FAIL: $*" >&2; exit 1; }

[[ -f "$ROOT/repos.exclude" ]] || fail "missing repos.exclude"
[[ -f "$ROOT/bump-cloudflare-dependencies/packages.allowlist" ]] || fail "missing packages.allowlist"
[[ -f "$ROOT/pr-branch-cleanup/branches.allowlist" ]] || fail "missing branches.allowlist"
[[ -f "$ROOT/fleet/auto-merge.catalog.json" ]] || fail "missing auto-merge.catalog.json"

load_repos_exclude "$ROOT"
name_in_list "cloudflare-docs" || fail "cloudflare-docs should be excluded"
name_in_list "mok1" && fail "mok1 should not be excluded"
[[ ${#REPOS_EXCLUDE[@]} -ge 6 ]] || fail "repos.exclude too short: ${#REPOS_EXCLUDE[@]}"

pkgs="$(list_file_names "$ROOT/bump-cloudflare-dependencies/packages.allowlist")"
echo "$pkgs" | grep -qx wrangler || fail "packages.allowlist missing wrangler"
echo "$pkgs" | grep -qx '@cloudflare/vitest-pool-workers' || fail "packages.allowlist missing @cloudflare/vitest-pool-workers"
echo "$pkgs" | grep -qx agents || fail "packages.allowlist missing agents"
echo "$pkgs" | grep -qx '@cloudflare/sandbox' || fail "packages.allowlist missing @cloudflare/sandbox"
echo "$pkgs" | grep -qx '@cloudflare/kumo' || fail "packages.allowlist missing @cloudflare/kumo"
echo "$pkgs" | grep -qx hono && fail "hono should not be on Cloudflare packages.allowlist"

echo "test-lists-lib: ok"
