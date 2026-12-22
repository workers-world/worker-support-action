#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CATALOG="$ROOT/fleet/catalog.mjs"

fail() { echo "FAIL: $*" >&2; exit 1; }

id="$(node "$CATALOG" match --title "chore: bump Cloudflare npm deps (peer-aware)" --head "chore/bump-cloudflare-npm-deps-2026-12-22")"
[[ "$id" == "npm-deps" ]] || fail "npm-deps match got '$id'"

id="$(node "$CATALOG" match --title "chore: bump worker-actions pins to actions/v0.2.83" --head "chore/bump-worker-actions-pins")"
[[ "$id" == "actions-pin" ]] || fail "actions-pin match got '$id'"

id="$(node "$CATALOG" match --title "chore: bump compatibility_date 至 2026-12-01" --head "chore/bump-compat-date-2026-12-01")"
[[ "$id" == "compat-date" ]] || fail "compat-date match got '$id'"

id="$(node "$CATALOG" match --title "chore(deps): bump framework_sdk_worker to v0.4.40" --head "chore/bump-sdk-pin-framework_sdk_worker")"
[[ "$id" == "sdk-pin" ]] || fail "sdk-pin match got '$id'"

id="$(node "$CATALOG" match --title "fix: bump vulnerable npm deps to patched versions" --head "chore/fix-vulnerable-deps-2026-12-22")"
[[ "$id" == "vuln" ]] || fail "vuln match got '$id'"

id="$(node "$CATALOG" match --title "chore(deps): pin framework_sdk_cli to 0.3.6" --head "bot/ww-sdk-pin-v0.3.6")"
[[ "$id" == "ww-sdk-pin" ]] || fail "ww-sdk-pin match got '$id'"

id="$(node "$CATALOG" match --title "docs: regenerate wt reference (bot)" --head "bot/wt-doc-regen")"
[[ "$id" == "ww-docs-regen" ]] || fail "ww-docs-regen match got '$id'"

id="$(node "$CATALOG" match --title "chore: actions bundle actions/v0.2.83 (pins + manifest) [skip actions-release]" --head "chore/actions-bundle-0.2.83")"
[[ "$id" == "bundle-backfill" ]] || fail "bundle-backfill match got '$id'"

id="$(node "$CATALOG" match --title "chore: align dev nested pins to actions/v0.2.82 (WW-303)" --head "chore/dev-align-nested-pins")"
[[ "$id" == "dev-pin-align" ]] || fail "dev-pin-align match got '$id'"

id="$(node "$CATALOG" match --title "chore: sync worker canonical configs" --head "chore/sync-worker-configs-20261222")"
[[ "$id" == "config-sync" ]] || fail "config-sync match got '$id'"

id="$(node "$CATALOG" match --title "feat: human feature" --head "cursor/foo")"
[[ -z "$id" ]] || fail "human PR should not match, got '$id'"

auto="$(node "$CATALOG" auto-merge --id npm-deps)"
[[ "$auto" == "true" ]] || fail "npm-deps autoMerge should be true"

# title 命中但 head 前缀不符 → 不合（避免误伤人手同标题）
id="$(node "$CATALOG" match --title "chore: bump Cloudflare npm deps (peer-aware)" --head "feature/manual")"
[[ -z "$id" ]] || fail "wrong head should not match, got '$id'"

id="$(node "$CATALOG" match --title "chore: actions bundle actions/v0.2.83 (pins + manifest) [skip actions-release]" --head "feature/manual")"
[[ -z "$id" ]] || fail "bundle-backfill wrong head should not match, got '$id'"

id="$(node "$CATALOG" match --title "chore: align dev nested pins to actions/v0.2.82 (WW-303)" --head "feature/manual")"
[[ -z "$id" ]] || fail "dev-pin-align wrong head should not match, got '$id'"

id="$(node "$CATALOG" match --title "release: worker-actions v0.2.83" --head "dev_00_05_00")"
[[ -z "$id" ]] || fail "release PR should not match, got '$id'"

auto="$(node "$CATALOG" auto-merge --id bundle-backfill)"
[[ "$auto" == "true" ]] || fail "bundle-backfill autoMerge should be true"

auto="$(node "$CATALOG" auto-merge --id dev-pin-align)"
[[ "$auto" == "true" ]] || fail "dev-pin-align autoMerge should be true"

auto="$(node "$CATALOG" auto-merge --id config-sync)"
[[ "$auto" == "false" ]] || fail "config-sync autoMerge should be false"

id="$(node "$CATALOG" match --title "chore: sync worker canonical configs" --head "feature/manual")"
[[ -z "$id" ]] || fail "config-sync wrong head should not match, got '$id'"

echo "test-fleet-catalog: ok"
