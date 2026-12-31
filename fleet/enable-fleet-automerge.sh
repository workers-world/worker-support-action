#!/usr/bin/env bash
# 按 catalog 启用 bot PR 的 squash auto-merge，并打 fleet:ready + fleet:<id>。
# 用法:
#   ./enable-fleet-automerge.sh --repo NAME --pr URL_OR_NUMBER --type npm-deps
#   ./enable-fleet-automerge.sh --repo workers-world/NAME --pr 12 --title T --head H
# 环境: GH_TOKEN；FLEET_CATALOG_PATH 可覆盖目录。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CATALOG_MJS="$SCRIPT_DIR/catalog.mjs"
ORG="${FLEET_ORG:-workers-world}"

REPO=""
PR=""
TYPE_ID=""
TITLE=""
HEAD=""

usage() {
  cat <<'EOF'
用法:
  ./enable-fleet-automerge.sh --repo NAME --pr URL_OR_NUMBER --type ID
  ./enable-fleet-automerge.sh --repo NAME --pr URL_OR_NUMBER --title T [--head H]
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo) REPO="${2:?}"; shift 2 ;;
    --pr) PR="${2:?}"; shift 2 ;;
    --type) TYPE_ID="${2:?}"; shift 2 ;;
    --title) TITLE="${2:?}"; shift 2 ;;
    --head) HEAD="${2:?}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown arg: $1" >&2; usage; exit 1 ;;
  esac
done

if [[ -z "$REPO" || -z "$PR" ]]; then
  usage
  exit 1
fi

if [[ "$REPO" != */* ]]; then
  REPO="$ORG/$REPO"
fi

pr_num="$PR"
if [[ "$PR" == *"/pull/"* ]]; then
  pr_num="${PR##*/}"
fi
if [[ -z "$pr_num" || ! "$pr_num" =~ ^[0-9]+$ ]]; then
  echo "::error::无法解析 PR number: $PR" >&2
  echo "FLEET_AUTOMERGE_FAIL $REPO: bad pr $PR"
  exit 1
fi

if ! command -v node >/dev/null 2>&1; then
  echo "::error::需要 node 读取 fleet catalog" >&2
  exit 1
fi

if [[ -z "$TYPE_ID" ]]; then
  TYPE_ID="$(node "$CATALOG_MJS" match --title "$TITLE" --head "$HEAD" || true)"
fi
if [[ -z "$TYPE_ID" ]]; then
  echo "::error::$REPO#$pr_num 未命中 fleet catalog（title=$TITLE head=$HEAD）" >&2
  echo "FLEET_AUTOMERGE_FAIL $REPO#$pr_num: catalog miss"
  exit 1
fi

READY_LABEL="$(node "$CATALOG_MJS" ready-label)"
TYPE_LABEL="$(node "$CATALOG_MJS" type-label --id "$TYPE_ID")"
AUTO="$(node "$CATALOG_MJS" auto-merge --id "$TYPE_ID")"

ensure_label() {
  local name="$1" color="$2" desc="$3"
  gh label create "$name" --repo "$REPO" --color "$color" --description "$desc" >/dev/null 2>&1 || true
}

# Idempotency only — not a substitute for diagnosing why gh pr edit failed historically.
pr_has_label() {
  local label="$1"
  gh pr view "$pr_num" --repo "$REPO" --json labels -q '.labels[].name' 2>/dev/null \
    | grep -qxF "$label"
}

add_pr_label() {
  local label="$1"
  local edit_err=""
  if pr_has_label "$label"; then
    echo "FLEET_LABEL $REPO#$pr_num $label (already on PR)"
    return 0
  fi
  if ! edit_err="$(gh pr edit "$pr_num" --repo "$REPO" --add-label "$label" 2>&1)"; then
    echo "::error::$REPO#$pr_num 添加 $label 失败: ${edit_err}" >&2
    echo "FLEET_LABEL_FAIL $REPO#$pr_num: $label: ${edit_err}"
    return 1
  fi
  echo "FLEET_LABEL $REPO#$pr_num $label"
  return 0
}

ensure_label "$READY_LABEL" "0E8A16" "Fleet bot PR ready for dev auto-merge when checks pass"
ensure_label "$TYPE_LABEL" "1D76DB" "Fleet bot PR type ${TYPE_ID}"

add_pr_label "$TYPE_LABEL" || true

if [[ "$AUTO" != "true" ]]; then
  gh pr edit "$pr_num" --repo "$REPO" --remove-label "$READY_LABEL" >/dev/null 2>&1 || true
  echo "FLEET_AUTOMERGE_SKIP $REPO#$pr_num type=$TYPE_ID autoMerge=false"
  if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    echo "FLEET_AUTOMERGE_SKIP $REPO#$pr_num type=$TYPE_ID autoMerge=false" >> "$GITHUB_STEP_SUMMARY"
  fi
  exit 0
fi

add_pr_label "$READY_LABEL" || true

merge_err=""
if merge_err="$(gh pr merge "$pr_num" --repo "$REPO" --auto --squash 2>&1)"; then
  echo "FLEET_AUTOMERGE $REPO#$pr_num type=$TYPE_ID squash auto-merge enabled"
  if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    echo "FLEET_AUTOMERGE $REPO#$pr_num type=$TYPE_ID squash auto-merge enabled" >> "$GITHUB_STEP_SUMMARY"
  fi
  exit 0
fi

echo "::error::$REPO#$pr_num enable auto-merge 失败: ${merge_err}" >&2
echo "FLEET_AUTOMERGE_FAIL $REPO#$pr_num: ${merge_err}"
if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
  echo "FLEET_AUTOMERGE_FAIL $REPO#$pr_num: ${merge_err}" >> "$GITHUB_STEP_SUMMARY"
fi
exit 1
