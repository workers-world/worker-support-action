#!/usr/bin/env bash
# 远程防漂移检查：clone workers-world org 下全部 Worker 仓，与 meta 仓 templates/worker/ canonical 对比。
# 本地日常检查用 sync-worker-configs.sh --check（共置目录，无需 clone）。
# 漂移仓输出表格；CONFIG_DRIFT_CREATE_ISSUE=1（默认）且覆盖完整时在 ISSUE_REPO 开 issue。
# CI 或本地均可运行（需 gh 与网络）。
#
# 基线纪律（GitOps 模型）：
#   - 报告是「as-of」一次性视图，修复前必须重新运行本检查，勿按 issue 清单盲修
#   - 仓身份由各仓 .ww-repo.json 的 type 声明（契约：framework_sdk_worker/meta/repo-meta）；
#     type ∈ {sdk, action, tool, app} 的仓 .github 自治，不做 worker 模板比对
#     （曾致 java-actions/container-actions 等被误报 .github 漂移）
#   - 任一 clone 失败（SKIP …: clone failed）或覆盖不完整时非零退出，避免残缺扫描报 success
#   - .github 比对依赖 worker-actions bundle；读不到模板时记 INCOMPLETE，禁止记成「.github 漂移」
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TEMPLATES_ROOT="${TEMPLATES_ROOT:-$REPO_ROOT/templates}"
ISSUE_REPO="${ISSUE_REPO:-workers-world/worker-support-action}"
TPL="$TEMPLATES_ROOT/worker"
WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT
AS_OF="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
CONFIG_DRIFT_CREATE_ISSUE="${CONFIG_DRIFT_CREATE_ISSUE:-1}"

# shellcheck source=config-sync-lib.sh
source "$SCRIPT_DIR/config-sync-lib.sh"
config_sync_resolve_paths

# 参与范围派生（勿写死仓单）：一律走 repo-meta CLI 门面（快照由 `ww wt deps --sync`
# 生成到 templates/github/repo-meta/，随本仓 templates sparse-checkout 下发）。
# worker 配置检查：participates config；.github 检查：GITHUB_SELF_GOVERNED_TYPES + python --check-one 双闸。
GITHUB_SELF_GOVERNED_TYPES="sdk action tool app"
META_CLI="$TEMPLATES_ROOT/github/repo-meta/repo-meta-cli.mjs"
[[ -f "$META_CLI" ]] || { echo "missing $META_CLI（先跑 ww wt deps --sync 生成快照）" >&2; exit 1; }

if ! config_sync_probe_github_bundle; then
  echo "INCOMPLETE: github bundle templates unavailable（拒绝把 --check-one 失败记成 .github 漂移）"
  exit 1
fi

ensure_gh_git_auth() {
  # 与 bump-compat-date/bump-worker-compat-date.sh 同级：有 GH_TOKEN 时配置 git HTTPS 凭据，
  # 否则裸 git clone 私有/组织仓会大面积 SKIP …: clone failed。
  if [[ -n "${GH_TOKEN:-}" ]] && command -v gh >/dev/null 2>&1; then
    gh auth setup-git
  fi
}

ensure_gh_git_auth

DRIFT_REPORT=""
WARN_REPORT=""
REPO_COUNT=0
DRIFT_COUNT=0
LISTED_COUNT=0
CLONE_SKIP_COUNT=0
CLONE_SKIP_REPORT=""
GITHUB_CHECK_INCOMPLETE=0

# Capture listing exit status explicitly: `for x in $(gh …)` with set -e does not
# fail the script when gh fails / returns empty, which would otherwise report success
# with checked=0 / listed=0 (false 「完成」).
list_out=""
if ! list_out="$(gh repo list workers-world --json name --jq '.[].name' --limit 200)"; then
  # stdout so tee / failure mail capture the reason (same as INCOMPLETE:).
  echo "FAIL: gh repo list workers-world failed"
  exit 1
fi
REPO_NAMES=()
while IFS= read -r name; do
  [[ -n "$name" ]] && REPO_NAMES+=("$name")
done <<< "$list_out"
LISTED_COUNT=${#REPO_NAMES[@]}
if [[ $LISTED_COUNT -eq 0 ]]; then
  echo "INCOMPLETE: listed=0 (empty org listing — refusing to report success)"
  exit 1
fi

for name in "${REPO_NAMES[@]}"; do
  clone_err="$WORKDIR/${name}.clone.err"
  if ! git clone --depth 1 --quiet "https://github.com/workers-world/$name.git" "$WORKDIR/$name" 2>"$clone_err"; then
    reason="$(tr '\n' ' ' <"$clone_err" | sed 's/[[:space:]]\+/ /g' | head -c 240)"
    echo "SKIP $name: clone failed${reason:+ — $reason}"
    CLONE_SKIP_COUNT=$((CLONE_SKIP_COUNT + 1))
    CLONE_SKIP_REPORT="${CLONE_SKIP_REPORT}- \`$name\`: ${reason:-unknown}"$'\n'
    continue
  fi
  REPO_COUNT=$((REPO_COUNT + 1))
  [[ ! -f "$WORKDIR/$name/package.json" ]] && continue

  # 仓身份（未声明 = WARN + 跳过；非法 = META-ERROR 记 FAIL）
  repo_meta_rc=0
  repo_type="$(node "$META_CLI" get "$WORKDIR/$name" 2>/dev/null)" || repo_meta_rc=$?
  if [[ $repo_meta_rc -eq 2 ]]; then
    echo "META-ERROR $name: $(node "$META_CLI" get "$WORKDIR/$name" 2>&1 >/dev/null | head -1)"
    DRIFT_COUNT=$((DRIFT_COUNT + 1))
    DRIFT_REPORT="${DRIFT_REPORT}- \`$name\`: .ww-repo.json 非法（修复后再跑）"$'\n'
    continue
  fi
  if [[ "$repo_type" == "null" ]]; then
    WARN_REPORT="${WARN_REPORT}- \`$name\`: 缺 .ww-repo.json（建议声明仓身份，见 framework_sdk_worker/meta/repo-meta）"$'\n'
    continue
  fi
  repo_type="$(node -e "const m=JSON.parse(process.argv[1]);console.log(m.type??'')" "$repo_type")"

  # worker 配置检查：participates config（type: worker 且 pipes.config 未退出）
  if ! node "$META_CLI" participates config "$WORKDIR/$name" 2>/dev/null; then
    continue
  fi

  issues=""
  [[ ! -f "$WORKDIR/$name/biome.json" ]] && issues="缺 biome.json"
  if [[ ! -f "$WORKDIR/$name/biome-shared.json" ]]; then
    issues="${issues:+$issues、}缺 biome-shared.json"
  elif ! cmp -s "$TPL/biome-shared.json" "$WORKDIR/$name/biome-shared.json"; then
    issues="${issues:+$issues、}biome-shared 漂移"
  fi
  if [[ -f "$WORKDIR/$name/.npmrc" ]] && { ! grep -qF '@workers-world:registry=https://npm.pkg.github.com' "$WORKDIR/$name/.npmrc" || ! grep -qF '//npm.pkg.github.com/:_authToken=${NODE_AUTH_TOKEN}' "$WORKDIR/$name/.npmrc"; }; then
    issues="${issues:+$issues、}.npmrc 漂移"
  fi
  # .github 比对：worker 类型（或未声明）才套标准模板；自治类型跳过
  github_check=0
  case " $GITHUB_SELF_GOVERNED_TYPES " in
    *" $repo_type "*) github_check=0 ;;
    *) github_check=1 ;;
  esac
  if [[ $github_check -eq 1 ]] && [[ -f "$WORKDIR/$name/.github/workflows/ci.yml" ]] && [[ -f "$TEMPLATES_ROOT/github/sync-worker-github-configs.py" ]]; then
    py_err="$WORKDIR/${name}.github.err"
    py_rc=0
    python3 "$TEMPLATES_ROOT/github/sync-worker-github-configs.py" --check-one "$WORKDIR/$name" "$name" >/dev/null 2>"$py_err" || py_rc=$?
    if [[ $py_rc -ne 0 ]]; then
      if grep -q 'missing bundle templates' "$py_err"; then
        echo "INCOMPLETE: $name github check missing bundle templates"
        GITHUB_CHECK_INCOMPLETE=1
      else
        issues="${issues:+$issues、}.github 漂移"
      fi
    fi
  fi

  if [[ -n "$issues" ]]; then
    DRIFT_COUNT=$((DRIFT_COUNT + 1))
    DRIFT_REPORT="${DRIFT_REPORT}- \`$name\`（type=${repo_type:-未声明}）: $issues"$'\n'
    echo "DRIFT: $name（type=${repo_type:-未声明}） → $issues"
  fi
done

echo "checked $REPO_COUNT repos, $DRIFT_COUNT drifted, $CLONE_SKIP_COUNT clone-skipped (listed $LISTED_COUNT, as-of $AS_OF)"

coverage_incomplete=0
if [[ $LISTED_COUNT -eq 0 ]] || [[ $CLONE_SKIP_COUNT -gt 0 ]] || [[ $REPO_COUNT -lt $LISTED_COUNT ]] || [[ $GITHUB_CHECK_INCOMPLETE -eq 1 ]]; then
  coverage_incomplete=1
fi

# 残缺覆盖下不开 drift issue（避免假阳性清单副作用）；完整覆盖才报告。
if [[ $coverage_incomplete -eq 0 ]] && [[ $DRIFT_COUNT -gt 0 ]] && [[ "$CONFIG_DRIFT_CREATE_ISSUE" == "1" ]] && [[ "${GH_TOKEN:-}" != "" ]] && command -v gh >/dev/null 2>&1; then
  gh issue create \
    --repo "$ISSUE_REPO" \
    --title "配置漂移：$DRIFT_COUNT 个仓偏离 templates/worker canonical" \
    --body "修复：\`workflow_dispatch\` 触发 [config-drift.yml](https://github.com/${ISSUE_REPO}/actions/workflows/config-drift.yml) 的 apply（模板领先才开 PR）；或本地 meta 仓 \`./sync-worker-configs.sh\`（biome/npmrc）与 \`./sync-worker-github-configs.sh\`（.github）后各仓提交。

> ⚠️ 修复前先重跑本检查——本报告是 as-of 快照，清单可能已过时。
> 基线：templates/worker canonical（.github 基线见 sync-worker-github-configs.py 内的 bundle tag）。
> worker-ahead（业务仓比模板新）不会被覆盖，须人工决定是否回写模板。

as-of：$AS_OF

漂移清单：

$DRIFT_REPORT" \
    >/dev/null
  echo "issue created"
fi

if [[ $coverage_incomplete -eq 1 ]]; then
  # stdout so `tee config-drift.log` captures INCOMPLETE for notify/summary parsing.
  echo "INCOMPLETE: clone_skip=$CLONE_SKIP_COUNT checked=$REPO_COUNT listed=$LISTED_COUNT drifted=$DRIFT_COUNT github_bundle=$GITHUB_CHECK_INCOMPLETE"
  if [[ -n "$CLONE_SKIP_REPORT" ]]; then
    echo "clone skip details:"
    printf '%s' "$CLONE_SKIP_REPORT"
  fi
  exit 1
fi
