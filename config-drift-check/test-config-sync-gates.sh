#!/usr/bin/env bash
# Fixture tests for config-sync gate 1 / gate 2 (no network).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=config-sync-lib.sh
source "$SCRIPT_DIR/config-sync-lib.sh"

fail() { echo "FAIL: $*" >&2; exit 1; }

WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT

git_init() {
  local dir="$1"
  mkdir -p "$dir"
  git -C "$dir" init -q
  git -C "$dir" config user.email "test@example.com"
  git -C "$dir" config user.name "test"
}

commit_file() {
  local dir="$1" rel="$2" content="$3" msg="$4"
  mkdir -p "$dir/$(dirname "$rel")"
  printf '%s' "$content" > "$dir/$rel"
  git -C "$dir" add "$rel"
  git -C "$dir" commit -q -m "$msg"
}

# --- pin helpers ---
pin_file="$WORKDIR/pin.yml"
printf 'uses: workers-world/worker-actions/.github/workflows/ci.yml@actions/v0.2.80\n' > "$pin_file"
got="$(config_sync_highest_pin_in_file "$pin_file")"
[[ "$got" == "0.2.80" ]] || fail "pin parse got '$got'"
config_sync_semver_gt "0.2.85" "0.2.80" || fail "0.2.85 should be > 0.2.80"
if config_sync_semver_gt "0.2.80" "0.2.85"; then
  fail "0.2.80 should not be > 0.2.85"
fi

# --- gate 1: missing biome templates ---
TEMPLATES_ROOT="$WORKDIR/templates-src/templates"
mkdir -p "$TEMPLATES_ROOT/worker" "$TEMPLATES_ROOT/github"
TPL="$TEMPLATES_ROOT/worker"
WORKER_ACTIONS_ROOT="$WORKDIR/templates-src/worker-actions"
CLOUDFLARE_WORK_ROOT="$WORKDIR/templates-src"
if config_sync_gate1 2>/dev/null; then
  fail "gate1 should fail when biome templates missing"
fi

printf '{}\n' > "$TPL/biome-shared.json"
printf '{}\n' > "$TPL/biome.json"
printf '@workers-world:registry=https://npm.pkg.github.com\n' > "$TPL/.npmrc"
printf '# stub\n' > "$TEMPLATES_ROOT/github/sync-worker-github-configs.py"

# --- gate 1: missing worker-actions ---
if config_sync_gate1 2>/dev/null; then
  fail "gate1 should fail when worker-actions missing"
fi
if config_sync_probe_github_bundle 2>/dev/null; then
  fail "probe should fail when worker-actions missing"
fi

# --- gate 1: manifest behind highest tag ---
git_init "$WORKER_ACTIONS_ROOT"
mkdir -p "$WORKER_ACTIONS_ROOT/templates" "$WORKER_ACTIONS_ROOT/manifest"
commit_file "$WORKER_ACTIONS_ROOT" "templates/ci-release-pr.yml" "ci v80\n" "ci 80"
commit_file "$WORKER_ACTIONS_ROOT" "templates/sync-default-branch.yml" "sync v80\n" "sync 80"
commit_file "$WORKER_ACTIONS_ROOT" "manifest/actions-bundle.yaml" $'current: actions/v0.2.80\n' "manifest 80"
git -C "$WORKER_ACTIONS_ROOT" tag actions/v0.2.80
commit_file "$WORKER_ACTIONS_ROOT" "templates/ci-release-pr.yml" "ci v85\n" "ci 85"
commit_file "$WORKER_ACTIONS_ROOT" "templates/sync-default-branch.yml" "sync v85\n" "sync 85"
git -C "$WORKER_ACTIONS_ROOT" tag actions/v0.2.85
# origin/master missing → falls back to file, still current=0.2.80 vs highest 0.2.85
if config_sync_gate1 2>"$WORKDIR/gate1.err"; then
  fail "gate1 should fail when manifest.current lags highest tag"
fi
grep -q 'manifest.current=actions/v0.2.80 != highest tag=actions/v0.2.85' "$WORKDIR/gate1.err" \
  || fail "gate1 lag message missing: $(cat "$WORKDIR/gate1.err")"

# catch up manifest
commit_file "$WORKER_ACTIONS_ROOT" "manifest/actions-bundle.yaml" $'current: actions/v0.2.85\n' "manifest 85"
config_sync_gate1 || fail "gate1 should pass when manifest matches highest tag and templates exist"

# --- gate 2 biome timestamps ---
meta="$WORKDIR/meta"
worker="$WORKDIR/worker"
git_init "$meta"
git_init "$worker"
commit_file "$meta" "templates/worker/biome-shared.json" $'{"v":1}\n' "tpl biome"
# worker biome newer than template
sleep 1
commit_file "$worker" "biome-shared.json" $'{"v":2}\n' "worker biome newer"
verdict="$(config_sync_gate2_file "$worker/biome-shared.json" "$meta/templates/worker/biome-shared.json" biome || true)"
[[ "$verdict" == "WORKER_AHEAD" ]] || fail "newer worker biome should be WORKER_AHEAD, got $verdict"

# missing worker file → ADD
rm -f "$worker/biome.json"
verdict="$(config_sync_gate2_file "$worker/biome.json" "$meta/templates/worker/biome.json" biome || true)"
[[ "$verdict" == "ADD" ]] || fail "missing biome.json should ADD, got $verdict"

# template newer
sleep 1
commit_file "$meta" "templates/worker/biome-shared.json" $'{"v":3}\n' "tpl biome newer"
verdict="$(config_sync_gate2_file "$worker/biome-shared.json" "$meta/templates/worker/biome-shared.json" biome || true)"
[[ "$verdict" == "TEMPLATE_AHEAD" ]] || fail "newer template biome should be TEMPLATE_AHEAD, got $verdict"

# --- gate 2 github pin monotonic ---
CONFIG_SYNC_TEMPLATE_PIN="actions/v0.2.85"
export CONFIG_SYNC_TEMPLATE_PIN WORKER_ACTIONS_ROOT
commit_file "$worker" ".github/workflows/ci.yml" $'uses: x@actions/v0.2.90\n' "worker pin ahead"
verdict="$(config_sync_gate2_github "$worker/.github/workflows/ci.yml" "templates/ci-release-pr.yml" || true)"
[[ "$verdict" == "WORKER_AHEAD" ]] || fail "newer worker pin should be WORKER_AHEAD, got $verdict"

commit_file "$worker" ".github/workflows/ci.yml" $'uses: x@actions/v0.2.80\n' "worker pin behind"
verdict="$(config_sync_gate2_github "$worker/.github/workflows/ci.yml" "templates/ci-release-pr.yml" || true)"
[[ "$verdict" == "TEMPLATE_AHEAD" ]] || fail "older worker pin should be TEMPLATE_AHEAD, got $verdict"

# --- npmrc append ---
printf 'legacy-peer-deps=true\n' > "$worker/.npmrc"
config_sync_npmrc_needs_append "$worker/.npmrc" || fail "npmrc missing registry should need append"
printf '@workers-world:registry=https://npm.pkg.github.com\n//npm.pkg.github.com/:_authToken=${NODE_AUTH_TOKEN}\n' > "$worker/.npmrc"
if config_sync_npmrc_needs_append "$worker/.npmrc"; then
  fail "complete npmrc should not need append"
fi

echo "test-config-sync-gates: ok"
