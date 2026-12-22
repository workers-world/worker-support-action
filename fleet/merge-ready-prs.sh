#!/usr/bin/env bash
# 收口 catalog 允许自动合入的 bot PR：checks 无 pending/失败且 MERGEABLE 则直接 squash merge。
# 用法:
#   ./merge-ready-prs.sh [--repo NAME] [--dry-run]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CATALOG_MJS="$SCRIPT_DIR/catalog.mjs"
ORG="${FLEET_ORG:-workers-world}"
SINGLE_REPO=""
DRY_RUN=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo) SINGLE_REPO="${2:?}"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help)
      echo "用法: ./merge-ready-prs.sh [--repo NAME] [--dry-run]"
      exit 0
      ;;
    *) echo "unknown arg: $1" >&2; exit 1 ;;
  esac
done

READY_LABEL="$(node "$CATALOG_MJS" ready-label)"
merged=0
skipped=0
failed=0
held=0

checks_block_reason() {
  local json="$1"
  jq -r '
    def states: [.statusCheckRollup[]? | (.state // .conclusion // "PENDING")];
    states as $s
    | if ($s | length) == 0 then ""
      elif ($s | map(select(. == "PENDING" or . == "IN_PROGRESS" or . == "QUEUED" or . == "WAITING" or . == "EXPECTED")) | length) > 0 then "pending"
      elif ($s | map(select(. != "SUCCESS" and . != "NEUTRAL" and . != "SKIPPED")) | length) > 0 then "failed"
      else ""
      end
  ' <<<"$json"
}

process_repo() {
  local name="$1"
  local repo="${ORG}/${name}"
  local prs
  if ! prs="$(gh pr list --repo "$repo" --state open --limit 50 \
    --json number,title,headRefName,labels,isDraft,mergeable,url,isCrossRepository 2>/dev/null)"; then
    echo "SKIP $name: 列 PR 失败（无权限或仓不存在）"
    skipped=$((skipped + 1))
    return 0
  fi
  local count
  count="$(jq 'length' <<<"$prs")"
  [[ "$count" -eq 0 ]] && return 0

  local i=0
  while [[ "$i" -lt "$count" ]]; do
    local row title head num draft mergeable url labels labels_csv cross type auto detail reason
    row="$(jq -c ".[$i]" <<<"$prs")"
    i=$((i + 1))
    title="$(jq -r '.title' <<<"$row")"
    head="$(jq -r '.headRefName' <<<"$row")"
    num="$(jq -r '.number' <<<"$row")"
    draft="$(jq -r '.isDraft' <<<"$row")"
    mergeable="$(jq -r '.mergeable' <<<"$row")"
    url="$(jq -r '.url' <<<"$row")"
    labels_csv="$(jq -r '[.labels[].name] | join(",")' <<<"$row")"
    cross="$(jq -r '.isCrossRepository' <<<"$row")"

    type="$(node "$CATALOG_MJS" match --title "$title" --head "$head" || true)"
    if [[ -z "$type" && "$labels_csv" != *"$READY_LABEL"* ]]; then
      continue
    fi
    if [[ -z "$type" ]]; then
      echo "HOLD $name#$num: 有 $READY_LABEL 但未命中 catalog，不合"
      held=$((held + 1))
      continue
    fi
    auto="$(node "$CATALOG_MJS" auto-merge --id "$type")"
    if [[ "$auto" != "true" ]]; then
      echo "SKIP $name#$num: type=$type autoMerge=false"
      skipped=$((skipped + 1))
      continue
    fi
    if [[ "$draft" == "true" ]]; then
      echo "HOLD $name#$num: draft"
      held=$((held + 1))
      continue
    fi
    if [[ "$cross" == "true" ]]; then
      echo "HOLD $name#$num: fork PR"
      held=$((held + 1))
      continue
    fi

    if ! detail="$(gh pr view "$num" --repo "$repo" --json mergeable,statusCheckRollup,state,isDraft 2>/dev/null)"; then
      echo "FAIL $name#$num: pr view 失败"
      failed=$((failed + 1))
      continue
    fi
    mergeable="$(jq -r '.mergeable' <<<"$detail")"
    reason="$(checks_block_reason "$detail")"
    if [[ -n "$reason" ]]; then
      echo "HOLD $name#$num: checks $reason ($url)"
      held=$((held + 1))
      continue
    fi
    if [[ "$mergeable" != "MERGEABLE" ]]; then
      echo "HOLD $name#$num: mergeable=$mergeable ($url)"
      held=$((held + 1))
      continue
    fi
    if [[ "$DRY_RUN" -eq 1 ]]; then
      echo "DRY-RUN MERGE $name#$num type=$type $url"
      merged=$((merged + 1))
      continue
    fi
    if gh pr merge "$num" --repo "$repo" --squash --delete-branch=false >/dev/null; then
      echo "MERGED $name#$num type=$type $url"
      merged=$((merged + 1))
    else
      echo "::error::$name#$num squash merge 失败" >&2
      echo "FAIL $name#$num: merge"
      failed=$((failed + 1))
    fi
  done
}

if [[ -n "$SINGLE_REPO" ]]; then
  process_repo "${SINGLE_REPO##*/}"
else
  while IFS= read -r name; do
    [[ -z "$name" ]] && continue
    process_repo "$name"
  done < <(gh repo list "$ORG" --limit 200 --json name,isArchived --jq '.[] | select(.isArchived==false) | .name')
fi

echo "fleet-merge-ready summary: merged=$merged held=$held skip=$skipped fail=$failed"
[[ "$failed" -eq 0 ]]
