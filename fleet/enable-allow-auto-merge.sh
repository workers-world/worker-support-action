#!/usr/bin/env bash
# 幂等打开 workers-world 各仓 Allow auto-merge，并保留 squash。
# 用法:
#   ./enable-allow-auto-merge.sh [--repo NAME] [--dry-run]
# 需要 GH_TOKEN 能改仓设置（admin）。
set -euo pipefail

ORG="${FLEET_ORG:-workers-world}"
SINGLE_REPO=""
DRY_RUN=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo) SINGLE_REPO="${2:?}"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help)
      echo "用法: ./enable-allow-auto-merge.sh [--repo NAME] [--dry-run]"
      exit 0
      ;;
    *) echo "unknown arg: $1" >&2; exit 1 ;;
  esac
done

ok=0
skip=0
fail=0

enable_one() {
  local name="$1"
  local json auto squash archived
  if ! json="$(gh api "repos/${ORG}/${name}" 2>/dev/null)"; then
    echo "FAIL $name: 读仓设置失败"
    fail=$((fail + 1))
    return 0
  fi
  archived="$(jq -r '.archived' <<<"$json")"
  auto="$(jq -r '.allow_auto_merge' <<<"$json")"
  squash="$(jq -r '.allow_squash_merge' <<<"$json")"
  if [[ "$archived" == "true" ]]; then
    echo "SKIP $name: archived"
    skip=$((skip + 1))
    return 0
  fi
  if [[ "$auto" == "true" && "$squash" == "true" ]]; then
    echo "OK $name: allow_auto_merge 已开"
    ok=$((ok + 1))
    return 0
  fi
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "DRY-RUN $name: allow_auto_merge=$auto allow_squash_merge=$squash → true/true"
    ok=$((ok + 1))
    return 0
  fi
  if gh api --method PATCH "repos/${ORG}/${name}" \
    -F allow_auto_merge=true \
    -F allow_squash_merge=true >/dev/null; then
    echo "PATCH $name: allow_auto_merge=true allow_squash_merge=true"
    ok=$((ok + 1))
  else
    echo "::error::$name PATCH allow_auto_merge 失败（GHA_TOKEN 需仓 admin）" >&2
    echo "FAIL $name: PATCH allow_auto_merge"
    fail=$((fail + 1))
  fi
}

if [[ -n "$SINGLE_REPO" ]]; then
  enable_one "${SINGLE_REPO##*/}"
else
  while IFS= read -r name; do
    [[ -z "$name" ]] && continue
    enable_one "$name"
  done < <(gh repo list "$ORG" --limit 200 --json name --jq '.[].name')
fi

echo "allow-auto-merge summary: ok=$ok skip=$skip fail=$fail"
[[ "$fail" -eq 0 ]]
