#!/usr/bin/env bash
# 远程把 worker canonical 配置同步到 org 仓并开 PR（WW-1610）。
# 前提：闸 1 模板源最新；闸 2 仅覆盖模板领先的文件，worker-ahead 跳过不覆盖。
# 用法：
#   ./sync-worker-configs-remote.sh --check --remote
#   ./sync-worker-configs-remote.sh --remote --apply [--repo NAME] [--dry-run]
# 环境：--remote 开 PR 需 gh + GH_TOKEN。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=../release/resolve-release-branch.sh
source "$REPO_ROOT/release/resolve-release-branch.sh"
# shellcheck source=config-sync-lib.sh
source "$SCRIPT_DIR/config-sync-lib.sh"
# shellcheck source=../bump-cloudflare-dependencies/fanout-batch-lib.sh
source "$REPO_ROOT/bump-cloudflare-dependencies/fanout-batch-lib.sh"

TEMPLATES_ROOT="${TEMPLATES_ROOT:-$REPO_ROOT/templates}"
ISSUE_REPO="${ISSUE_REPO:-workers-world/worker-support-action}"
TPL="$TEMPLATES_ROOT/worker"
META_CLI="$TEMPLATES_ROOT/github/repo-meta/repo-meta-cli.mjs"
GITHUB_PY="$TEMPLATES_ROOT/github/sync-worker-github-configs.py"
GITHUB_SELF_GOVERNED_TYPES="sdk action tool app"
CONFIG_SYNC_PR_TITLE="chore: sync worker canonical configs"
CONFIG_SYNC_HEAD_PREFIX="chore/sync-worker-configs-"

MODE="check"
REMOTE=0
DRY_RUN=0
SINGLE_REPO=""

usage() {
  cat <<'EOF'
用法:
  ./sync-worker-configs-remote.sh --check --remote [--repo NAME]
  ./sync-worker-configs-remote.sh --remote --apply [--repo NAME] [--dry-run]

选项:
  --check       列出将写入 / worker-ahead / 跳过的仓（有发现仍 exit 0；INCOMPLETE 则 exit 1）
  --apply       写文件并开 PR
  --remote      遍历 workers-world org
  --repo NAME   只处理单个仓
  --dry-run     只打印将开的 PR
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --check) MODE="check"; shift ;;
    --apply) MODE="apply"; shift ;;
    --remote) REMOTE=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --repo) SINGLE_REPO="${2:?}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "未知参数: $1" >&2; usage; exit 1 ;;
  esac
done

if [[ "$REMOTE" -ne 1 ]]; then
  echo "必须 --remote（本脚本只做 org clone 路径）" >&2
  usage
  exit 1
fi
if [[ "$MODE" == "apply" || "$MODE" == "check" ]]; then
  :
else
  usage
  exit 1
fi

[[ -f "$META_CLI" ]] || { echo "missing $META_CLI" >&2; exit 1; }
config_sync_resolve_paths

ensure_gh_git_auth() {
  if [[ -n "${GH_TOKEN:-}" ]] && command -v gh >/dev/null 2>&1; then
    gh auth setup-git
  fi
}

ensure_git_identity() {
  if [[ -z "$(git config --get user.email 2>/dev/null || true)" ]]; then
    git config --global user.email "41898282+github-actions[bot]@users.noreply.github.com"
  fi
  if [[ -z "$(git config --get user.name 2>/dev/null || true)" ]]; then
    git config --global user.name "github-actions[bot]"
  fi
}

clone_org_repo() {
  local name="$1" dest="$2"
  if command -v gh >/dev/null 2>&1 && [[ -n "${GH_TOKEN:-}" ]]; then
    gh repo clone "workers-world/$name" "$dest" -- --quiet
  else
    git clone --quiet "https://github.com/workers-world/${name}.git" "$dest"
  fi
}

cleanup_workdir() {
  local dir="$1"
  rm -rf "$dir"
  trap - RETURN
}

repo_participates_config() {
  local dir="$1"
  local rc=0
  node "$META_CLI" participates config "$dir" || rc=$?
  if [[ $rc -eq 2 ]]; then
    echo "META-ERROR: .ww-repo.json 非法" >&2
    return 1
  fi
  return $rc
}

github_template_rel_for() {
  case "$1" in
    ci.yml) echo "templates/ci-release-pr.yml" ;;
    sync-default-branch.yml) echo "templates/sync-default-branch.yml" ;;
    ci-transient-rematch.yml) echo "templates/ci-transient-rematch.yml" ;;
    *) return 1 ;;
  esac
}

# Apply canonical files into repo_dir. Sets globals via nameref-like files:
# writes WOULD_WRITE / SKIPPED lists to stdout as KEY=value lines? Use files.
# Prints:
#   WRITE <path>
#   SKIP <path> <reason>
# Returns 0 if any WRITE.
plan_and_apply_repo() {
  local name="$1"
  local repo_dir="$2"
  local do_write="$3" # 1 write, 0 plan only
  local wrote=0
  local verdict=""

  # biome.json：仅缺失时新增，不覆盖已有仓级内容
  if [[ ! -f "$repo_dir/biome.json" ]]; then
    echo "WRITE biome.json (ADD)"
    if [[ "$do_write" -eq 1 ]]; then
      cp "$TPL/biome.json" "$repo_dir/biome.json"
    fi
    wrote=1
  fi

  if [[ ! -f "$repo_dir/biome-shared.json" ]]; then
    echo "WRITE biome-shared.json (ADD)"
    if [[ "$do_write" -eq 1 ]]; then
      cp "$TPL/biome-shared.json" "$repo_dir/biome-shared.json"
    fi
    wrote=1
  elif ! cmp -s "$TPL/biome-shared.json" "$repo_dir/biome-shared.json"; then
    verdict="$(config_sync_gate2_file "$repo_dir/biome-shared.json" "$TPL/biome-shared.json" biome || true)"
    if [[ "$verdict" == "TEMPLATE_AHEAD" ]]; then
      echo "WRITE biome-shared.json ($verdict)"
      if [[ "$do_write" -eq 1 ]]; then
        cp "$TPL/biome-shared.json" "$repo_dir/biome-shared.json"
      fi
      wrote=1
    else
      echo "SKIP biome-shared.json ($verdict)"
    fi
  fi

  if config_sync_npmrc_needs_append "$repo_dir/.npmrc"; then
    echo "WRITE .npmrc (APPEND registry lines)"
    if [[ "$do_write" -eq 1 ]]; then
      config_sync_append_npmrc "$repo_dir/.npmrc"
    fi
    wrote=1
  fi

  # .github：先让 python 写出期望内容，再按闸 2 把不允许覆盖的文件还原
  local repo_type=""
  repo_type="$(node "$META_CLI" get "$repo_dir" 2>/dev/null || true)"
  if [[ -n "$repo_type" && "$repo_type" != "null" ]]; then
    repo_type="$(node -e "const m=JSON.parse(process.argv[1]);console.log(m.type??'')" "$repo_type")"
  fi
  local github_check=1
  case " $GITHUB_SELF_GOVERNED_TYPES " in
    *" $repo_type "*) github_check=0 ;;
  esac

  if [[ $github_check -eq 1 ]] && [[ -f "$repo_dir/.github/workflows/ci.yml" ]] && [[ -f "$GITHUB_PY" ]]; then
    local backup
    backup="$(mktemp -d)"
    mkdir -p "$backup"
    local wf
    for wf in ci.yml sync-default-branch.yml ci-transient-rematch.yml; do
      if [[ -f "$repo_dir/.github/workflows/$wf" ]]; then
        cp "$repo_dir/.github/workflows/$wf" "$backup/$wf"
      fi
    done

    local py_err py_rc=0
    py_err="$(mktemp)"
    python3 "$GITHUB_PY" --sync-one "$repo_dir" "$name" >/dev/null 2>"$py_err" || py_rc=$?
    if [[ $py_rc -ne 0 ]]; then
      if grep -q 'missing bundle templates' "$py_err"; then
        echo "INCOMPLETE $name: github sync missing bundle templates"
        rm -rf "$backup" "$py_err"
        return 2
      fi
      echo "SKIP $name: github sync failed: $(tr '\n' ' ' <"$py_err" | head -c 200)"
      # restore anything python may have written
      for wf in ci.yml sync-default-branch.yml ci-transient-rematch.yml; do
        if [[ -f "$backup/$wf" ]]; then
          cp "$backup/$wf" "$repo_dir/.github/workflows/$wf"
        elif [[ -f "$repo_dir/.github/workflows/$wf" && ! -f "$backup/$wf" ]]; then
          rm -f "$repo_dir/.github/workflows/$wf"
        fi
      done
      rm -rf "$backup" "$py_err"
    else
      rm -f "$py_err"
      for wf in ci.yml sync-default-branch.yml ci-transient-rematch.yml; do
        local now="$repo_dir/.github/workflows/$wf"
        local orig="$backup/$wf"
        local changed=0
        if [[ -f "$now" && -f "$orig" ]] && ! cmp -s "$now" "$orig"; then
          changed=1
        elif [[ -f "$now" && ! -f "$orig" ]]; then
          changed=1
        elif [[ ! -f "$now" && -f "$orig" ]]; then
          changed=1
        fi
        [[ "$changed" -eq 1 ]] || continue

        local tpl_rel=""
        tpl_rel="$(github_template_rel_for "$wf" || true)"
        if [[ ! -f "$orig" ]]; then
          # 业务仓缺文件：视为模板领先，允许新增
          echo "WRITE .github/workflows/$wf (ADD)"
          wrote=1
          if [[ "$do_write" -ne 1 ]]; then
            rm -f "$now"
          fi
          continue
        fi

        # 闸 2 必须看业务仓路径（git 时间戳）；backup 副本没有仓历史，会误判 UNKNOWN。
        local expected
        expected="$(mktemp)"
        cp "$now" "$expected"
        cp "$orig" "$now"
        verdict="$(config_sync_gate2_github "$now" "$tpl_rel" || true)"
        if [[ "$verdict" == "TEMPLATE_AHEAD" || "$verdict" == "ADD" ]]; then
          echo "WRITE .github/workflows/$wf ($verdict)"
          wrote=1
          if [[ "$do_write" -eq 1 ]]; then
            cp "$expected" "$now"
          fi
        else
          echo "SKIP .github/workflows/$wf ($verdict)"
        fi
        rm -f "$expected"
      done
      rm -rf "$backup"
    fi
  fi

  [[ "$wrote" -eq 1 ]]
}

existing_open_pr() {
  local name="$1"
  gh pr list --repo "workers-world/$name" --state open --json headRefName,url \
    --jq ".[] | select(.headRefName | startswith(\"${CONFIG_SYNC_HEAD_PREFIX}\")) | .url" 2>/dev/null | head -1
}

pr_body() {
  local writes="$1"
  local skips="$2"
  cat <<EOF
## Summary
- 将 biome / .npmrc / .github 对齐 \`templates/worker\` 与 worker-actions bundle（仅模板领先的文件）
- worker-ahead 文件未覆盖

## 写入
${writes:-（无）}

## 跳过
${skips:-（无）}

## 合并
catalog \`config-sync.autoMerge=false\`：请人审后再合。确认无覆盖问题后再改 catalog。
EOF
}

open_remote_pr() {
  local name="$1"
  local repo_dir="$2"
  local branch bump_branch pr_url day
  local writes="" skips="" line

  if ! repo_participates_config "$repo_dir"; then
    echo "SKIP $name: 不参与 config 管道"
    return 1
  fi
  [[ -f "$repo_dir/package.json" ]] || {
    echo "SKIP $name: 无 package.json"
    return 1
  }

  local existing
  existing="$(existing_open_pr "$name" || true)"
  if [[ -n "$existing" ]]; then
    echo "SKIP $name: 已有 open config-sync PR $existing"
    return 1
  fi

  local plan_out plan_rc=0
  plan_out="$(plan_and_apply_repo "$name" "$repo_dir" 0)" || plan_rc=$?
  echo "$plan_out" | sed "s/^/$name: /"
  if [[ "$plan_rc" -eq 2 ]] || echo "$plan_out" | grep -q 'INCOMPLETE'; then
    return 2
  fi
  writes="$(echo "$plan_out" | grep '^WRITE ' || true)"
  skips="$(echo "$plan_out" | grep '^SKIP ' || true)"
  if [[ -z "$writes" ]]; then
    echo "SKIP $name: 无模板领先文件可写"
    return 1
  fi

  if [[ "$MODE" == "check" || "$DRY_RUN" -eq 1 ]]; then
    echo "DRY-RUN PR workers-world/$name"
    return 0
  fi

  branch="$(resolve_release_branch "$repo_dir")" || {
    echo "SKIP $name: 无法解析 dev 分支"
    return 1
  }
  day="$(date -u +%Y%m%d)"
  bump_branch="${CONFIG_SYNC_HEAD_PREFIX}${day}"
  git -C "$repo_dir" fetch origin "$branch" --quiet
  git -C "$repo_dir" checkout -B "$bump_branch" "origin/$branch" --quiet
  git -C "$repo_dir" reset --hard "origin/$branch" --quiet
  git -C "$repo_dir" clean -fd --quiet

  # checkout 后工作区回到基线，重新 apply 并写入
  plan_and_apply_repo "$name" "$repo_dir" 1 >/dev/null

  git -C "$repo_dir" add -A
  if git -C "$repo_dir" diff --cached --quiet; then
    echo "SKIP $name: apply 后无 staged 变更"
    return 1
  fi
  git -C "$repo_dir" commit -m "$CONFIG_SYNC_PR_TITLE" --quiet
  git -C "$repo_dir" push -u origin "$bump_branch" --quiet
  gh label create "fleet:config-sync" --repo "workers-world/$name" --color "1D76DB" \
    --description "Fleet bot PR type config-sync" >/dev/null 2>&1 || true
  pr_url="$(gh pr create \
    --repo "workers-world/$name" \
    --base "$branch" \
    --head "$bump_branch" \
    --title "$CONFIG_SYNC_PR_TITLE" \
    --label "fleet:config-sync" \
    --body "$(pr_body "$writes" "$skips")")"
  echo "PR $name: $pr_url"
  if ! bash "$REPO_ROOT/fleet/enable-fleet-automerge.sh" --repo "$name" --pr "$pr_url" --type config-sync; then
    echo "FLEET_AUTOMERGE_FAIL $name: $pr_url" >&2
  fi
  echo "$pr_url"
}

run_remote() {
  local workdir pr_count=0 skip_count=0 fail_count=0 incomplete=0
  local name pr_line
  local -a pr_urls=()
  local -a leftover=()
  workdir="$(mktemp -d)"
  trap 'cleanup_workdir "$workdir"' RETURN

  if ! config_sync_gate1; then
    echo "INCOMPLETE: gate 1 failed — refusing to open config-sync PRs"
    exit 1
  fi
  CONFIG_SYNC_TEMPLATE_PIN="$(config_sync_manifest_current || true)"
  export CONFIG_SYNC_TEMPLATE_PIN

  ensure_gh_git_auth
  ensure_git_identity

  if [[ -n "$SINGLE_REPO" ]]; then
    FANOUT_BATCHING=0
  else
    FANOUT_BATCHING="${FANOUT_BATCHING:-1}"
  fi
  fanout_reset_state
  fanout_log_config

  process_one() {
    local n="$1"
    local dir="$workdir/$n"
    local rc=0
    local out=""
    out="$(open_remote_pr "$n" "$dir")" || rc=$?
    printf '%s\n' "$out"
    if [[ "$rc" -eq 2 ]]; then
      incomplete=1
      fail_count=$((fail_count + 1))
      return 0
    fi
    if echo "$out" | grep -qE '^https://|^PR '; then
      pr_line="$(echo "$out" | grep -E '^https://' | tail -1 || true)"
      if [[ -z "$pr_line" ]]; then
        pr_line="$(echo "$out" | sed -n 's/^PR [^:]*: //p' | tail -1)"
      fi
      if [[ "$pr_line" == http* ]]; then
        pr_urls+=("$pr_line")
        pr_count=$((pr_count + 1))
        fanout_note_pr_opened "$n" "$pr_line"
      elif [[ "$MODE" == "check" || "$DRY_RUN" -eq 1 ]]; then
        pr_count=$((pr_count + 1))
      else
        skip_count=$((skip_count + 1))
      fi
    else
      skip_count=$((skip_count + 1))
      if echo "$out" | grep -q 'WORKER_AHEAD\|UNKNOWN'; then
        leftover+=("- \`$n\`")
      fi
    fi
  }

  if [[ -n "$SINGLE_REPO" ]]; then
    if ! clone_org_repo "$SINGLE_REPO" "$workdir/$SINGLE_REPO"; then
      echo "FAIL $SINGLE_REPO: clone failed"
      echo "INCOMPLETE: clone failed"
      exit 1
    fi
    process_one "$SINGLE_REPO"
  else
    local list_out=""
    if ! list_out="$(gh repo list workers-world --json name --jq '.[].name' --limit 200)"; then
      echo "FAIL: gh repo list workers-world failed"
      exit 1
    fi
    while IFS= read -r name; do
      [[ -n "$name" ]] || continue
      if ! clone_org_repo "$name" "$workdir/$name"; then
        echo "FAIL $name: clone failed"
        fail_count=$((fail_count + 1))
        incomplete=1
        continue
      fi
      process_one "$name"
      rm -rf "$workdir/$name"
    done <<< "$list_out"
  fi

  fanout_flush_remaining_batch

  echo "remote summary: pr=$pr_count skip=$skip_count fail=$fail_count leftover=${#leftover[@]}"
  if [[ ${#pr_urls[@]} -gt 0 ]]; then
    printf 'PR URLs:\n'
    printf '%s\n' "${pr_urls[@]}"
  fi

  if [[ "$MODE" == "apply" && "$DRY_RUN" -eq 0 && ${#leftover[@]} -gt 0 && "${GH_TOKEN:-}" != "" ]] && command -v gh >/dev/null 2>&1; then
    gh issue create \
      --repo "$ISSUE_REPO" \
      --title "配置漂移残留：${#leftover[@]} 个仓未能自动对齐 canonical" \
      --body "apply 已对模板领先的仓开 PR。下列仓仍有 worker-ahead / 无法判定新旧的文件，未覆盖：

$(printf '%s\n' "${leftover[@]}")

请人审后决定是否回写 templates。" \
      >/dev/null || true
    echo "issue created (leftover)"
  fi

  if [[ "$incomplete" -eq 1 ]]; then
    echo "INCOMPLETE: clone or github bundle failure during apply"
    exit 1
  fi
}

run_remote
